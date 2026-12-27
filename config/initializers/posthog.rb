Rails.application.config.after_initialize do
  posthog_enabled = Rails.env.production? && ENV["POSTHOG_PROJECT_TOKEN"].present?

  Rails.application.config.x.posthog_enabled = posthog_enabled

  PostHog.api_key = posthog_enabled ? ENV["POSTHOG_PROJECT_TOKEN"] : nil
  PostHog.host = ENV.fetch("POSTHOG_HOST", "https://us.i.posthog.com")
end
