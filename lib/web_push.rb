require "base64"
require "json"
require "net/http"
require "openssl"
require "uri"

# Web Push delivery (RFC 8291 aes128gcm encryption, RFC 8292 VAPID) over
# Net::HTTP. JWT ES256 signatures are raw R||S, converted to/from the
# ASN.1 DER form OpenSSL produces.
module WebPush
  class Error < RuntimeError; end
  class ConfigurationError < Error; end

  class ResponseError < Error
    attr_reader :response, :host

    def initialize(response, host)
      @response = response
      @host = host
      super "host: #{host}, #{response.inspect}\nbody:\n#{response.body}"
    end
  end

  class InvalidSubscription < ResponseError; end
  class ExpiredSubscription < ResponseError; end
  class Unauthorized < ResponseError; end
  class PayloadTooLarge < ResponseError; end
  class TooManyRequests < ResponseError; end
  class PushServiceError < ResponseError; end

  class VapidKey
    def self.from_keys(public_key, private_key)
      new.tap { |key| key.send(:set_keys!, public_key, private_key) }
    end

    attr_reader :curve

    def initialize(curve = nil)
      @curve = curve || OpenSSL::PKey::EC.generate("prime256v1")
    end

    def public_key
      Base64.urlsafe_encode64(@curve.public_key.to_bn.to_s(2))
    end

    def public_key_for_push_header
      public_key.delete("=")
    end

    def private_key
      Base64.urlsafe_encode64(@curve.private_key.to_s(2))
    end

    private
      def set_keys!(public_key, private_key)
        group = OpenSSL::PKey::EC::Group.new("prime256v1")
        point = OpenSSL::PKey::EC::Point.new(group, OpenSSL::BN.new(Base64.urlsafe_decode64(public_key.to_s), 2))
        asn1 = OpenSSL::ASN1::Sequence([
          OpenSSL::ASN1::Integer.new(1),
          OpenSSL::ASN1::OctetString.new(OpenSSL::BN.new(Base64.urlsafe_decode64(private_key.to_s), 2).to_s(2)),
          OpenSSL::ASN1::ObjectId.new("prime256v1", 0, :EXPLICIT),
          OpenSSL::ASN1::BitString.new(point.to_octet_string(:uncompressed), 1, :EXPLICIT)
        ])
        @curve = OpenSSL::PKey::EC.new(asn1.to_der)
      end
  end

  class << self
    def generate_key
      VapidKey.new
    end

    def payload_send(message: "", endpoint:, p256dh: "", auth: "", vapid: {}, ttl: 60 * 60 * 24 * 7 * 4, urgency: "normal", open_timeout: nil, read_timeout: nil, ssl_timeout: nil)
      uri = URI.parse(endpoint)
      payload = message.present? ? encrypt(message, p256dh, auth) : nil
      headers = { "Ttl" => ttl.to_s, "Urgency" => urgency.to_s }
      if payload
        headers["Content-Type"] = "application/octet-stream"
        headers["Content-Encoding"] = "aes128gcm"
        headers["Content-Length"] = payload.bytesize.to_s
      end
      headers["Authorization"] = vapid_header(uri, vapid) if vapid&.any?

      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = uri.scheme == "https"
      http.ssl_timeout = ssl_timeout if ssl_timeout
      http.open_timeout = open_timeout if open_timeout
      http.read_timeout = read_timeout if read_timeout
      request = Net::HTTP::Post.new(uri.request_uri, headers)
      request.body = payload || ""
      response = http.request(request)
      verify_response(response, uri.host)
      response
    end

    def encrypt(message, p256dh, auth)
      raise ArgumentError, "message cannot be blank" if message.blank?
      raise ArgumentError, "p256dh cannot be blank" if p256dh.blank?
      raise ArgumentError, "auth cannot be blank" if auth.blank?

      salt = SecureRandom.random_bytes(16)
      server = OpenSSL::PKey::EC.generate("prime256v1")
      server_public = server.public_key.to_bn
      group = OpenSSL::PKey::EC::Group.new("prime256v1")
      client_public_bn = OpenSSL::BN.new(Base64.urlsafe_decode64(p256dh), 2)
      client_public = OpenSSL::PKey::EC::Point.new(group, client_public_bn)
      shared_secret = server.dh_compute_key(client_public)

      info = "WebPush: info\0".b + client_public_bn.to_s(2) + server_public.to_s(2)
      prk = OpenSSL::KDF.hkdf(shared_secret, salt: Base64.urlsafe_decode64(auth), info: info, hash: "SHA256", length: 32)
      key = OpenSSL::KDF.hkdf(prk, salt: salt, info: "Content-Encoding: aes128gcm\0", hash: "SHA256", length: 16)
      nonce = OpenSSL::KDF.hkdf(prk, salt: salt, info: "Content-Encoding: nonce\0", hash: "SHA256", length: 12)
      ciphertext = aes_gcm_encrypt(message, key, nonce)

      server_public_bytes = [ server_public.to_s(16) ].pack("H*")
      raise ArgumentError, "encrypted payload is too big" if ciphertext.bytesize > 4096

      salt + [ ciphertext.bytesize ].pack("N") + [ server_public_bytes.bytesize ].pack("C") + server_public_bytes + ciphertext
    end

    private
      def aes_gcm_encrypt(plaintext, key, nonce)
        cipher = OpenSSL::Cipher.new("aes-128-gcm")
        cipher.encrypt
        cipher.key = key
        cipher.iv = nonce
        # One record: plaintext + delimiter byte 0x02 + empty padding, then tag.
        cipher.update(plaintext) + cipher.update("\x02\x00".b) + cipher.final + cipher.auth_tag
      end

      def vapid_header(uri, vapid)
        key = VapidKey.from_keys(vapid.fetch(:public_key), vapid.fetch(:private_key))
        audience = "#{uri.scheme}://#{uri.host}"
        jwt = encode_jwt(key.curve, { "aud" => audience, "exp" => Time.now.to_i + vapid.fetch(:expiration, 12 * 60 * 60), "sub" => vapid.fetch(:subject, "mailto:sender@example.com") })
        "vapid t=#{jwt},k=#{key.public_key_for_push_header}"
      end

      def encode_jwt(curve, payload)
        header = Base64.urlsafe_encode64({ "typ" => "JWT", "alg" => "ES256" }.to_json, padding: false)
        body = Base64.urlsafe_encode64(payload.to_json, padding: false)
        signing_input = "#{header}.#{body}"
        signature = curve.sign("SHA256", signing_input)
        "#{signing_input}.#{Base64.urlsafe_encode64(der_to_raw(signature), padding: false)}"
      end

      def der_to_raw(der)
        sequence = OpenSSL::ASN1.decode(der)
        sequence.value.map { |integer| integer.value.to_s(2).rjust(32, "\x00".b)[-32, 32] }.join
      end

      def verify_response(response, host)
        case response
        when Net::HTTPGone then raise ExpiredSubscription.new(response, host)
        when Net::HTTPNotFound then raise InvalidSubscription.new(response, host)
        when Net::HTTPUnauthorized, Net::HTTPForbidden then raise Unauthorized.new(response, host)
        when Net::HTTPBadRequest
          raise Unauthorized.new(response, host) if response.message == "UnauthorizedRegistration"

          raise ResponseError.new(response, host)
        when Net::HTTPRequestEntityTooLarge then raise PayloadTooLarge.new(response, host)
        when Net::HTTPTooManyRequests then raise TooManyRequests.new(response, host)
        when Net::HTTPServerError then raise PushServiceError.new(response, host)
        when Net::HTTPSuccess then true
        else raise ResponseError.new(response, host)
        end
      end
  end
end
