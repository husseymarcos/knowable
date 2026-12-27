module Billing
  # Lemon Squeezy webhook receiver. Subscription events sync the row the
  # entitlement policy reads; order/payment events synced charge rows the
  # app never reads, so they are acknowledged without storing anything.
  class WebhooksController < ActionController::Base
    skip_forgery_protection

    SUBSCRIPTION_EVENTS = %w[
      subscription_created
      subscription_updated
      subscription_cancelled
      subscription_expired
      subscription_paused
      subscription_unpaused
      subscription_resumed
    ].freeze

    def create
      secret = LemonSqueezy.signing_secret
      if secret.blank?
        Rails.logger.error("[billing] Lemon Squeezy signing secret is not configured")
        return head :internal_server_error
      end
      return head :unauthorized unless valid_signature?(secret)

      event = parse_event
      return head :bad_request unless event

      if SUBSCRIPTION_EVENTS.include?(event.dig("meta", "event_name"))
        Subscription.sync_from_webhook(event)
      end
      head :ok
    end

    private
      def parse_event
        JSON.parse(request.raw_post)
      rescue JSON::ParserError
        Rails.logger.warn("[billing] Lemon Squeezy webhook body was not JSON")
        nil
      end

      def valid_signature?(secret)
        signature = request.headers["X-Signature"].to_s
        expected = OpenSSL::HMAC.hexdigest("sha256", secret, request.raw_post)
        signature.bytesize == expected.bytesize &&
          ActiveSupport::SecurityUtils.secure_compare(expected, signature)
      end
  end
end
