class SessionsController < ApplicationController
  skip_before_action :authenticate, only: %i[ new create ]
  rate_limit to: 5, within: 15.minutes, only: :create, with: -> { redirect_to login_path, alert: "Please wait before trying to sign in again." }

  def new
    redirect_to signed_in_root_path if authenticated?
  end

  def destroy
    PostHog.capture(distinct_id: Current.user.posthog_distinct_id, event: "user_logged_out") if Current.user
    Current.session.destroy!
    cookies.delete(:session_id)
    redirect_to root_path, notice: "You are signed out."
  end

  def create
    user = User.find_by(email: email)

    if user&.authenticate(params.expect(:password))
      if user.confirmed?
        start_session_for(user)
        identify_user(user)
        PostHog.capture(distinct_id: user.posthog_distinct_id, event: "user_logged_in", properties: { login_method: "email" })
        redirect_to signed_in_root_path(user)
      else
        remember_signup(user)
        redirect_to registration_path, alert: "Please confirm your email before signing in."
      end
    else
      redirect_to login_path, alert: "Email or password is incorrect."
    end
  end

  private
    def email
      User.normalize_value_for(:email, params.expect(:email))
    end
end
