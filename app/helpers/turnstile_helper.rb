module TurnstileHelper
  def turnstile_form_data
    return {} unless Turnstile.enabled?

    { controller: "turnstile", action: "submit->turnstile#submit", turnstile_site_key_value: Turnstile.site_key }
  end

  def turnstile_widget
    tag.div(class: "auth-turnstile", data: { turnstile_target: "widget" }) if Turnstile.enabled?
  end
end
