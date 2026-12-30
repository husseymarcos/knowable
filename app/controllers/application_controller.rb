class ApplicationController < ActionController::Base
  # Rails' rate_limit captures its store when a controller class loads. Delegating
  # to the app cache keeps production on the configured store while tests can
  # swap in a counting cache.
  RATE_LIMIT_STORE = Module.new do
    def self.increment(...) = Rails.cache.increment(...)
  end

  include ActiveStorage::SetCurrent

  allow_browser versions: :modern
  stale_when_importmap_changes
  before_action :set_current_session
  before_action :authenticate
  helper_method :authenticated?

  private
    def authenticate
      redirect_to login_path(return_to: request.fullpath), alert: "Sign in to continue." unless Current.session
    end

    def set_current_session
      session_id = cookies.signed[:session_id]
      Current.session = session_id && Session.active.includes(:user).find_by(id: session_id)
    end

    # Who to show "Check your email" to. Set only after a signup or the right password.
    # The salt ties it to that password: once someone else signs up with the address, it stops working.
    def remember_signup(user)
      session[:signup] = [ user.id, user.password_salt ]
    end

    def authenticated?
      Current.user.present?
    end

    def start_session_for(user)
      session = user.sessions.create!(ip_address: request.remote_ip, user_agent: request.user_agent)
      cookies.signed.permanent[:session_id] = { value: session.id, httponly: true, same_site: :lax, secure: Rails.env.production? }
    end

    def track_event(event, properties = {})
      PostHog.capture(distinct_id: Current.user.posthog_distinct_id, event: event, properties: properties)
    end

    def identify_user(user)
      PostHog.identify(distinct_id: user.posthog_distinct_id, properties: user.posthog_properties)
    end

    def current_user
      Current.user
    end
    helper_method :current_user

    def signed_in_root_path(user = Current.user)
      user.courses.exists? ? home_path : onboarding_path
    end
end
