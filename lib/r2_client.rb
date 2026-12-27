require "net/http"
require "openssl"
require "uri"

# S3 Signature Version 4 for private R2 objects. Sign the exact encoded path
# sent on the wire, including any repeated slashes in the object key.
class R2Client
  ALGORITHM = "AWS4-HMAC-SHA256"

  def initialize(endpoint:, bucket:, access_key_id:, secret_access_key:, region: "auto", force_path_style: false)
    @endpoint = URI(endpoint)
    @endpoint.host = "#{bucket}.#{@endpoint.host}" unless force_path_style
    @prefix = force_path_style ? "/#{bucket}/" : "/"
    @access_key_id = access_key_id
    @secret_access_key = secret_access_key
    @region = region
  end

  def request(method, key, headers: {}, query: {}, body: nil, &block)
    uri = object_uri(key, query)
    signed = signed_headers(method, key, headers:, query:, body:)
    signed["accept-encoding"] = "identity" # Preserve the stored bytes for checksum verification.
    request = Net::HTTPGenericRequest.new(method, !body.nil?, method != "HEAD", uri, signed)
    request.body_stream = body if body
    Net::HTTP.start(uri.hostname, uri.port, use_ssl: uri.scheme == "https", open_timeout: 5, read_timeout: 60) do |http|
      # A retry cannot rewind an upload or retract bytes already yielded to a reader.
      http.max_retries = 0 if body || block
      http.request(request, &block)
    end
  end

  def signed_headers(method, key, headers: {}, query: {}, body: nil, time: Time.now.utc)
    uri = object_uri(key, query)
    digest = Digest::SHA256.new
    if body
      body.rewind
      while (chunk = body.read(1.megabyte))
        digest.update(chunk)
      end
      body.rewind
      headers = headers.merge("content-length" => body.size.to_s)
    end
    headers = headers.transform_keys(&:downcase).merge("host" => uri.authority,
      "x-amz-date" => timestamp(time), "x-amz-content-sha256" => digest.hexdigest)
    names = headers.keys.sort.join(";")
    signature = sign(method, uri, headers, digest.hexdigest, time)
    headers.merge("authorization" => "#{ALGORITHM} Credential=#{credential(time)}, SignedHeaders=#{names}, Signature=#{signature}")
  end

  def presign(method, key, expires_in:, query: {}, headers: {}, time: Time.now.utc)
    headers = headers.transform_keys(&:downcase).merge("host" => @endpoint.authority)
    uri = object_uri(key, query.merge(
      "X-Amz-Algorithm" => ALGORITHM, "X-Amz-Credential" => credential(time),
      "X-Amz-Date" => timestamp(time), "X-Amz-Expires" => expires_in.to_i,
      "X-Amz-SignedHeaders" => headers.keys.sort.join(";")
    ))
    uri.query += "&X-Amz-Signature=#{sign(method, uri, headers, "UNSIGNED-PAYLOAD", time)}"
    uri.to_s
  end

  private
    def escape(value) = URI.encode_uri_component(value).gsub("%7E", "~").gsub("*", "%2A")

    def object_uri(key, query)
      uri = @endpoint.dup
      uri.path = @prefix + escape(key).gsub("%2F", "/")
      uri.query = query.map { |k, v| "#{escape(k)}=#{escape(v.to_s)}" }.sort.join("&") if query.any?
      uri
    end

    def timestamp(time) = time.getutc.strftime("%Y%m%dT%H%M%SZ")
    def scope(time) = [ timestamp(time).first(8), @region, "s3", "aws4_request" ]
    def credential(time) = [ @access_key_id, *scope(time) ].join("/")

    def sign(method, uri, headers, payload, time)
      names = headers.keys.sort
      canonical_headers = names.map { |name| "#{name}:#{headers.fetch(name).to_s.squish}\n" }.join
      canonical = [ method, uri.path, uri.query, canonical_headers, names.join(";"), payload ].join("\n")
      string = [ ALGORITHM, timestamp(time), scope(time).join("/"), Digest::SHA256.hexdigest(canonical) ].join("\n")
      key = scope(time).reduce("AWS4#{@secret_access_key}") { |secret, part| OpenSSL::HMAC.digest("SHA256", secret, part) }
      OpenSSL::HMAC.hexdigest("SHA256", key, string)
    end
end
