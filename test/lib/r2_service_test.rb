require "test_helper"

class R2ServiceTest < ActiveSupport::TestCase
  test "uploads, reads, streams, ranges and deletes private objects" do
    with_service([ 200, "" ], [ 200, "" ], [ 200, "hello" ], [ 200, "hello" ], [ 206, "ell" ], [ 204, "" ]) do |service, requests|
      service.upload("file", StringIO.new("hello"), checksum: Digest::MD5.base64digest("hello"), content_type: "text/plain")
      assert service.exist?("file")
      assert_equal "hello", service.download("file")
      streamed = +""
      service.download("file") { |chunk| streamed << chunk }
      assert_equal "hello", streamed
      assert_equal "ell", service.download_chunk("file", 1...4)
      service.delete("file")

      assert_equal %w[PUT HEAD GET GET GET DELETE], requests.map(&:method)
      assert_equal Digest::MD5.base64digest("hello"), requests.first.headers["content-md5"]
      assert_equal "bytes=1-3", requests.fetch(4).headers["range"]
    end
  end

  test "missing objects, permission failures and checksum mismatches are distinct" do
    with_service([ 404, "" ], [ 404, "" ], [ 403, "" ], [ 400, "<Error><Code>BadDigest</Code></Error>" ]) do |service|
      assert_not service.exist?("missing")
      assert_raises(ActiveStorage::FileNotFoundError) { service.download("missing") }
      assert_raises(ActiveStorage::Service::R2Service::Error) { service.exist?("private") }
      assert_raises(ActiveStorage::IntegrityError) { service.upload("file", StringIO.new("hello"), checksum: "bad") }
    end
  end

  test "deletes only matching variants across paginated listings" do
    first = "<ListBucketResult xmlns='http://s3.amazonaws.com/doc/2006-03-01/'><Contents><Key>variants/a/1</Key></Contents><IsTruncated>true</IsTruncated><NextContinuationToken>ab+</NextContinuationToken></ListBucketResult>"
    last = "<ListBucketResult><Contents><Key>variants/a/2</Key></Contents></ListBucketResult>"
    with_service([ 200, first ], [ 204, "" ], [ 200, last ], [ 204, "" ]) do |service, requests|
      service.delete_prefixed("variants/a/")
      assert_equal [ "/files/variants/a/1", "/files/variants/a/2" ], requests.select { |r| r.method == "DELETE" }.map(&:path)
      assert_includes requests.fetch(2).path, "continuation-token=ab%2B"
    end
  end

  test "signs browser downloads and binds direct uploads to the expected headers" do
    with_service do |service|
      url = service.url("file", expires_in: 5.minutes, filename: ActiveStorage::Filename.new("a b.pdf"), disposition: :inline, content_type: "application/pdf")
      params = URI.decode_www_form(URI(url).query).to_h
      assert_equal "application/pdf", params["response-content-type"]
      assert_includes params["response-content-disposition"], "a b.pdf"
      assert_equal "300", params["X-Amz-Expires"]
      upload = service.url_for_direct_upload("file", expires_in: 5.minutes, content_length: 10, checksum: "abc", content_type: "application/pdf")
      assert_equal "content-length;content-md5;content-type;host", URI.decode_www_form(URI(upload).query).to_h["X-Amz-SignedHeaders"]
    end
  end

  test "Active Storage stores the original PDF, preview and cached variant on R2" do
    objects = {}
    store = lambda do |request|
      objects[request.path] = request.body if request.method == "PUT"
      request.method == "GET" ? objects.fetch(request.path) : ""
    end

    with_service(*Array.new(6) { [ 200, store ] }) do |service, requests|
      ActiveStorage::Blob.stub(:services, { service.name => service, service.name.to_s => service }) do
        blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(file_fixture("short_lecture.pdf").binread),
          filename: "lecture.pdf", content_type: "application/pdf", service_name: service.name)
        preview = blob.preview(resize_to_fill: [ 480, 640 ]).processed
        data = preview.download

        assert_equal [ 480, 640 ], Vips::Image.new_from_buffer(data, "").size
        assert_equal 3, objects.size
        assert_equal %w[PUT GET PUT GET PUT GET], requests.map(&:method)
      end
    end
  end

  private
    def with_service(*responses)
      server = LocalHttpServer.new(responses)
      service = ActiveStorage::Service.configure(:test_r2, test_r2: {
        service: "R2", endpoint: server.url, bucket: "files", force_path_style: true,
        access_key_id: "example", secret_access_key: "secret"
      })
      yield service, server.requests
    ensure
      server&.finish
    end
end
