module Billing
  class TrustedRedirect
    class Untrusted < StandardError; end

    ALLOWED_HOSTS = %w[ shop.knowablestudy.com lemonsqueezy.com ].freeze

    def self.verify!(url)
      new(url).verify!
    end

    def initialize(url)
      @uri = URI.parse(url.to_s)
    rescue URI::InvalidURIError
      raise Untrusted, "untrusted billing redirect: #{url.inspect}"
    end

    def verify!
      raise Untrusted, "untrusted billing redirect: #{@uri}" unless trusted?

      @uri.to_s
    end

    private
      def trusted?
        @uri.scheme == "https" && allowed_host?
      end

      def allowed_host?
        host = @uri.host
        return false if host.blank?

        host.in?(ALLOWED_HOSTS) || host.end_with?(".lemonsqueezy.com")
      end
  end
end
