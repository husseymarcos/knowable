Rails.application.config.after_initialize do
  ActionMailer::Base.add_delivery_method :resend_api, ResendDelivery
  ResendDelivery.api_key = Rails.application.credentials.dig(:resend, :api_key)
end
