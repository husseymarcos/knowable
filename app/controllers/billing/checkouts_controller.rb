module Billing
  class CheckoutsController < ApplicationController
    def create
      variant = variant_for(interval)
      # An annual request must never quietly become a monthly charge. If the yearly variant is
      # not configured, say so instead of taking the student's money on the wrong plan.
      return unavailable("Annual billing is not available right now. Monthly billing is.") unless variant

      checkout = Current.user.payment_processor.checkout(
        variant_id: variant,
        checkout_data: {
          email: Current.user.email,
          name: Current.user.name,
          custom: { passthrough: Pay::LemonSqueezy.passthrough(owner: Current.user) }
        }
      )
      track_event("checkout_initiated", billing_interval: interval)
      redirect_to Billing::TrustedRedirect.verify!(checkout.url), allow_other_host: true
    rescue Billing::TrustedRedirect::Untrusted, Pay::Error, ::LemonSqueezy::Error, Faraday::Error => error
      # A provider failure is not the student's fault and must not read as a crash. The detail
      # stays in the log; the page never sees the provider's words or our credentials.
      Rails.logger.error("[checkout] #{interval} checkout failed: #{error.class}: #{error.message}")
      unavailable("We couldn't reach our payment provider. Nothing has been charged. Please try again.")
    end

    private
      def interval
        params.fetch(:interval, "month") == "year" ? "year" : "month"
      end

      def credentials = Rails.application.credentials.lemon_squeezy

      # Each interval resolves to its own variant. Annual deliberately has no fallback: a yearly
      # request must never be charged on the monthly or legacy plan by accident.
      def variant_for(interval)
        selected = interval == "year" ? credentials.annual_variant_id : credentials.monthly_variant_id
        selected.presence || (interval == "month" ? credentials.variant_id : nil)
      end

      def unavailable(message)
        redirect_to pricing_path, alert: message
      end
  end
end
