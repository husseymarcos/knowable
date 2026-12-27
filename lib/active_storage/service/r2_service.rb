require "active_storage/service"
require "r2_client"

class ActiveStorage::Service::R2Service < ActiveStorage::Service
  class Error < StandardError; end

  def initialize(**options)
    @client = R2Client.new(**options)
  end

  def upload(key, io, checksum: nil, filename: nil, content_type: nil, disposition: nil, custom_metadata: {}, **)
    headers = headers_for_direct_upload(key, checksum:, content_type:, custom_metadata:)
    headers["Content-Disposition"] = content_disposition_with(filename:, type: disposition) if filename && disposition
    instrument :upload, key:, checksum: do
      response = @client.request("PUT", key, body: io, headers:)
      raise ActiveStorage::IntegrityError if response.code == "400" && response.body.to_s.include?("<Code>BadDigest</Code>")
      check(response)
    end
  end

  def download(key, &block)
    instrument(block ? :streaming_download : :download, key:) do
      if block
        @client.request("GET", key) { |response| check(response).read_body(&block) }
      else
        check(@client.request("GET", key)).body.b
      end
    end
  end

  def download_chunk(key, range)
    instrument :download_chunk, key:, range: do
      last = range.exclude_end? ? range.end - 1 : range.end
      response = check(@client.request("GET", key, headers: { "Range" => "bytes=#{range.begin}-#{last}" }))
      raise Error, "R2 ignored the requested range" unless response.code == "206"
      response.body.b
    end
  end

  def exist?(key)
    instrument :exist, key: do |payload|
      response = @client.request("HEAD", key)
      check(response) unless response.code == "404"
      payload[:exist] = response.code != "404"
    end
  end

  def delete(key)
    instrument :delete, key: do
      response = @client.request("DELETE", key)
      check(response) unless response.code == "404"
    end
  end

  def delete_prefixed(prefix)
    raise ArgumentError, "Missing object prefix" if prefix.blank?

    instrument :delete_prefixed, prefix: do
      query = { "list-type" => "2", "prefix" => prefix }
      loop do
        response = check(@client.request("GET", "", query:))
        page = Nokogiri::XML(response.body) { |config| config.strict.nonet }.remove_namespaces!
        page.xpath("/ListBucketResult/Contents/Key").each do |node|
          raise Error, "Unexpected key outside prefix" unless node.text.start_with?(prefix)
          delete(node.text)
        end
        break unless page.at_xpath("/ListBucketResult/IsTruncated")&.text == "true"

        token = page.at_xpath("/ListBucketResult/NextContinuationToken")&.text
        raise Error, "Missing continuation token" if token.blank? || token == query["continuation-token"]
        query["continuation-token"] = token
      end
    end
  end

  def headers_for_direct_upload(key, content_type:, checksum:, custom_metadata: {}, **)
    metadata = custom_metadata.transform_keys { |name| "x-amz-meta-#{name}" }
    metadata.merge("Content-Type" => content_type, "Content-MD5" => checksum).compact
  end

  def url_for_direct_upload(key, expires_in:, content_length:, **options)
    headers = headers_for_direct_upload(key, **options).merge("Content-Length" => content_length.to_s)
    @client.presign("PUT", key, expires_in:, headers:)
  end

  private
    def private_url(key, expires_in:, filename:, disposition:, content_type:, **)
      @client.presign("GET", key, expires_in:, query: {
        "response-content-disposition" => content_disposition_with(type: disposition, filename:),
        "response-content-type" => content_type
      })
    end

    def check(response)
      raise ActiveStorage::FileNotFoundError if response.code == "404"
      raise Error, "R2 returned HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)
      response
    end
end
