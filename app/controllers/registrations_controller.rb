class RegistrationsController < ApplicationController
  skip_before_action :authenticate
  rate_limit to: 5, within: 15.minutes, only: :create, with: -> { redirect_to signup_path, alert: "Please wait before creating another account." }

  def create
    user = User.find_by(email: email) || User.find_by(unconfirmed_email: email)

    if user&.confirmed? || user&.sessions&.exists?
      redirect_to login_path, alert: "An account already exists with that email. Sign in instead."
    else
      register(user)
      redirect_to login_path, notice: "Check your email to confirm your account."
    end
  rescue ActiveRecord::RecordInvalid => error
    redirect_to signup_path, alert: error.record.errors.full_messages.to_sentence
  end

  private
    def register(user)
      if user
        user.assign_attributes(registration_params)
        user.unconfirmed_email = nil
        user.save!
        user.magic_links.destroy_all
      else
        user = User.create!(registration_params)
        identify_user(user)
        PostHog.capture(distinct_id: user.posthog_distinct_id, event: "user_signed_up", properties: { signup_method: "form" })
      end

      ConfirmationMailer.email_confirmation(user, MagicLink.issue_for(user)).deliver_later
    end

    def registration_params
      params.expect(user: %i[ name email password ])
    end

    def email
      User.normalize_value_for(:email, registration_params[:email])
    end
end
