posthog_enabled = Rails.env.production? && ENV["POSTHOG_PROJECT_TOKEN"].present?

Rails.application.config.x.posthog_enabled = posthog_enabled

PostHog.init(silence_disabled_client_error: true) do |config|
  config.api_key = posthog_enabled ? ENV["POSTHOG_PROJECT_TOKEN"] : nil
  config.host = ENV.fetch("POSTHOG_HOST", "https://us.i.posthog.com")
end

PostHog::Rails.configure do |config|
  config.auto_capture_exceptions = posthog_enabled
  config.report_rescued_exceptions = posthog_enabled
  config.auto_instrument_active_job = posthog_enabled
  config.capture_user_context = true
  config.current_user_method = :current_user
  config.user_id_method = :posthog_distinct_id
end
