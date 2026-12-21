module Billing
  class PortalsController < ApplicationController
    def create
      # The same policy that decides who is Pro. A student whose subscription is cancelled but
      # still inside the period they paid for has to be able to reach the portal to resume it.
      subscription = Current.user.paid_subscriptions.order(ends_at: :asc, created_at: :desc).first
      raise ActionController::BadRequest, "No subscription found" unless subscription

      redirect_to Billing::TrustedRedirect.verify!(subscription.portal_url), allow_other_host: true
    end
  end
end
