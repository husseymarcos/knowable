class MagicLinksController < ApplicationController
  skip_before_action :authenticate

  def show
    if (user = MagicLink.consume(params[:id]))
      user.confirm_email!
      start_session_for(user)
      identify_user(user)
      PostHog.capture(distinct_id: user.posthog_distinct_id, event: "email_confirmed")
      redirect_to signed_in_root_path(user), notice: "Your email is confirmed. Welcome to Knowable."
    else
      redirect_to login_path, alert: "That confirmation link is invalid or expired."
    end
  end
end
