require "test_helper"

class R2ClientTest < ActiveSupport::TestCase
  # AWS S3 examples for header and query-string authentication.
  EXAMPLE = {
    endpoint: "https://s3.amazonaws.com", bucket: "examplebucket", region: "us-east-1",
    access_key_id: "AKIAIOSFODNN7EXAMPLE", secret_access_key: "wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY"
  }
  DATE = Time.utc(2013, 5, 24)

  test "signs the AWS range request" do
    headers = R2Client.new(**EXAMPLE).signed_headers("GET", "test.txt", headers: { "Range" => "bytes=0-9" }, time: DATE)

    assert_equal "examplebucket.s3.amazonaws.com", headers["host"]
    assert_equal "AWS4-HMAC-SHA256 Credential=AKIAIOSFODNN7EXAMPLE/20130524/us-east-1/s3/aws4_request, " \
      "SignedHeaders=host;range;x-amz-content-sha256;x-amz-date, " \
      "Signature=f0e8bdb87c964420e857bd35b5d6ed310bd44f0170aba48dd91039c6036bdb41", headers["authorization"]
  end

  test "presigns the AWS download example" do
    url = R2Client.new(**EXAMPLE).presign("GET", "test.txt", expires_in: 1.day, time: DATE)
    assert_equal "https://examplebucket.s3.amazonaws.com/test.txt?X-Amz-Algorithm=AWS4-HMAC-SHA256&" \
      "X-Amz-Credential=AKIAIOSFODNN7EXAMPLE%2F20130524%2Fus-east-1%2Fs3%2Faws4_request&" \
      "X-Amz-Date=20130524T000000Z&X-Amz-Expires=86400&X-Amz-SignedHeaders=host&" \
      "X-Amz-Signature=aeeed9bbccd4d02ee5c0109b86d86835f995330da4c265957d157751f604d404", url
  end

  test "path-style requests hash and send the same binary payload" do
    data = "a\xFFb".b
    server = LocalHttpServer.new([ [ 200, "" ], [ 200, data ], [ 204, "" ] ])
    client = R2Client.new(endpoint: server.url, bucket: "files", force_path_style: true, access_key_id: "example", secret_access_key: "secret")
    key = "a//b +~*%/ñ"

    client.request("PUT", key, body: StringIO.new(data), headers: { "Content-Type" => "application/octet-stream" })
    assert_equal data, client.request("GET", key).body.b
    client.request("DELETE", key)

    assert_equal %w[PUT GET DELETE], server.requests.map(&:method)
    assert_equal [ "/files/a//b%20%2B~%2A%25/%C3%B1" ], server.requests.map(&:path).uniq
    upload = server.requests.first
    assert_equal data, upload.body.b
    assert_equal "127.0.0.1:#{server.port}", upload.headers["host"]
    assert_equal Digest::SHA256.hexdigest(data), upload.headers["x-amz-content-sha256"]
    assert_includes upload.headers["authorization"], "/auto/s3/aws4_request"
  ensure
    server&.finish
  end
end
