Rails.application.configure do
  config.content_security_policy do |policy|
    policy.default_src :self
    policy.font_src :self, :data
    policy.img_src :self, :data
    policy.object_src :none
    policy.script_src :self, "https://k.knowablestudy.com", "https://us.posthog.com", "https://challenges.cloudflare.com"
    policy.frame_src :self, "https://challenges.cloudflare.com"
    policy.connect_src :self, "https://k.knowablestudy.com", "https://us.posthog.com", "wss://knowablestudy.com", "wss://www.knowablestudy.com",
      "https://api.open-meteo.com", "https://geocoding-api.open-meteo.com"
    policy.style_src :self, :unsafe_inline
    policy.base_uri :none
    policy.form_action :self, "https://*.lemonsqueezy.com", "https://shop.knowablestudy.com"
    policy.frame_ancestors :none
  end

  # Import maps boot from an inline module script. A per-request nonce permits
  # that script without weakening the rest of the script policy.
  config.content_security_policy_nonce_generator = ->(_request) { SecureRandom.base64(16) }
  config.content_security_policy_nonce_directives = %w[script-src]
end
