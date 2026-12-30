require "json"
require "net/http"
require "uri"

# Cloudflare Turnstile: tells people from bots on the forms that send email.
# Off until both keys are set, so development and tests need no Cloudflare account.
module Turnstile
  VERIFY_URL = URI("https://challenges.cloudflare.com/turnstile/v0/siteverify")
  FIELD = "cf-turnstile-response"

  # Only these mean the visitor failed. Anything else is Cloudflare or our own keys, and
  # must not close signup: the email limits still hold while the check is unavailable.
  VISITOR_ERRORS = %w[ missing-input-response invalid-input-response timeout-or-duplicate ].freeze

  class << self
    attr_writer :transport

    def site_key = ENV["TURNSTILE_SITE_KEY"].presence
    def secret_key = ENV["TURNSTILE_SECRET_KEY"].presence
    def enabled? = site_key.present? && secret_key.present?

    def human?(token, remote_ip:)
      return true unless enabled?
      return false unless token.is_a?(String) && token.present?

      result = transport.call("secret" => secret_key, "response" => token, "remoteip" => remote_ip)
      return true if result["success"]

      errors = Array(result["error-codes"])
      return false if errors.intersect?(VISITOR_ERRORS)

      unavailable(errors.join(", "))
    rescue JSON::ParserError, IOError, SocketError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError => error
      unavailable(error.class)
    end

    # Callable receiving the form fields and returning a parsed Hash. The test seam.
    def transport
      @transport ||= method(:post_to_cloudflare)
    end

    private
      def unavailable(reason)
        Rails.logger.error("[turnstile] Check unavailable, letting the request through: #{reason}")
        true
      end

      def post_to_cloudflare(fields)
        http = Net::HTTP.new(VERIFY_URL.host, VERIFY_URL.port)
        http.use_ssl = true
        http.open_timeout = 3
        http.read_timeout = 5
        request = Net::HTTP::Post.new(VERIFY_URL.request_uri)
        request.set_form_data(fields)
        JSON.parse(http.request(request).body)
      end
  end
end
