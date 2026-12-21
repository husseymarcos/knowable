class PushSubscriptionsController < ApplicationController
  def show
    render json: { enabled: Current.session.push_subscriptions.exists? }
  end

  def create
    return head :service_unavailable unless PushSubscription.configured?
    attributes = params.expect(subscription: [:endpoint, keys: [:p256dh, :auth]])
    subscription = PushSubscription.find_or_initialize_by(endpoint: attributes[:endpoint])
    subscription.assign_attributes(session: Current.session, p256dh: attributes.dig(:keys, :p256dh), auth: attributes.dig(:keys, :auth))
    subscription.save!
    head :created
  rescue ActiveRecord::RecordInvalid
    head :unprocessable_content
  end

  def destroy
    Current.session.push_subscriptions.where(endpoint: params.expect(:endpoint)).destroy_all
    head :no_content
  end
end
