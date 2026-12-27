require "json"
require "net/http"
require "uri"

module Billing
  # Lemon Squeezy HTTP API client (JSON:API envelope) and credential lookup.
  # Credentials resolve as ENV["LEMON_SQUEEZY_*"] first, then Rails
  # credentials, matching the lookup the pay gem used.
  class LemonSqueezy
    Error = Class.new(StandardError)

    API_BASE = "https://api.lemonsqueezy.com/v1"

    class << self
      attr_writer :api_base

      def api_base
        @api_base || API_BASE
      end

      def api_key = credential(:api_key)
      def store_id = credential(:store_id)
      def signing_secret = credential(:signing_secret)

      def create_checkout(variant_id:, email:, name:, passthrough:)
        body = {
          "data" => {
            "type" => "checkouts",
            "attributes" => {
              "product_options" => { "redirect_url" => redirect_url },
              "checkout_data" => {
                "email" => email,
                "name" => name,
                "custom" => { "passthrough" => passthrough }
              }
            },
            "relationships" => {
              "store" => { "data" => { "type" => "stores", "id" => store_id.to_s } },
              "variant" => { "data" => { "type" => "variants", "id" => variant_id.to_s } }
            }
          }
        }
        data = post_json("checkouts", body)
        url = data.dig("data", "attributes", "url")
        raise Error, "Lemon Squeezy checkout response had no url" if url.blank?

        url
      end

      def subscription_portal_url(subscription_id)
        data = get_json("subscriptions/#{subscription_id}")
        data.dig("data", "attributes", "urls", "customer_portal")
      end

      private
        def credential(name)
          value = ENV["LEMON_SQUEEZY_#{name.to_s.upcase}"]
          return value unless value.nil?

          [
            Rails.application.credentials.dig(Rails.env.to_sym, :lemon_squeezy, name),
            Rails.application.credentials.dig(:lemon_squeezy, name)
          ].compact.first
        rescue ActiveSupport::MessageEncryptor::InvalidMessage
          nil
        end

        def redirect_url
          host = Rails.application.config.action_mailer.default_url_options&.dig(:host) ||
                 Rails.application.routes.default_url_options[:host]
          base = host ? "https://#{host}/" : Rails.application.routes.url_helpers.root_url
          uri = URI(base)
          query = URI.decode_www_form(uri.query.to_s).to_h.merge("lemon_squeezy_order_id" => "[order_id]")
          uri.query = URI.encode_www_form(query.to_a)
          uri.to_s.gsub("%5Border_id%5D", "[order_id]")
        end

        def get_json(path)
          uri = URI(path_with_base(path))
          request_json(Net::HTTP::Get.new(uri.request_uri), uri)
        end

        def post_json(path, body)
          uri = URI(path_with_base(path))
          request = Net::HTTP::Post.new(uri.request_uri, "Content-Type" => "application/vnd.api+json")
          request.body = body.to_json
          request_json(request, uri)
        end

        def path_with_base(path)
          "#{api_base}/#{path}"
        end

        def request_json(request, uri)
          http = Net::HTTP.new(uri.host, uri.port)
          http.use_ssl = uri.scheme == "https"
          http.open_timeout = 10
          http.read_timeout = 30
          request["Authorization"] = "Bearer #{api_key}"
          request["Accept"] = "application/vnd.api+json"
          response = http.request(request)
          handle_response(response)
        rescue Error
          raise
        rescue Net::OpenTimeout, Net::ReadTimeout, Timeout::Error, IOError, SocketError,
               Errno::ECONNRESET, Errno::ECONNREFUSED, Errno::EPIPE, OpenSSL::SSL::SSLError => error
          raise Error, "Lemon Squeezy connection failed: #{error.class}"
        end

        def handle_response(response)
          return JSON.parse(response.body) if response.is_a?(Net::HTTPSuccess)

          raise Error, "Lemon Squeezy API error #{response.code}: #{response.body.to_s[0, 300]}"
        end
    end
  end
end
