class RegistrationsController < ApplicationController
  include EmailAbuseProtection

  SITE_HOURLY_LIMIT = 60
  SENDING = %i[ create update resend ].freeze

  skip_before_action :authenticate
  before_action :require_signup, only: %i[ show update resend ]
  rate_limit to: 5, within: 15.minutes, only: SENDING, with: -> { redirect_to retry_path, alert: "Please wait a few minutes before trying again." }
  protect_email_form only: SENDING, known_address: :resend, retry_path: :retry_path, per_address: 3, within: 1.day,
    limited: -> { redirect_to retry_path, alert: "We already sent that address several emails. Check your inbox and spam folder, or try again tomorrow." }
  rate_limit to: SITE_HOURLY_LIMIT, within: 1.hour, only: SENDING, name: "site", by: -> { "all" }, store: RATE_LIMIT_STORE, with: :refuse_signup_surge

  rescue_from(ActiveRecord::RecordInvalid) { |error| redirect_to retry_path, alert: error.record.errors.full_messages.to_sentence }

  def show
    @resend_wait = MagicLink.resend_wait_for(@signup)
  end

  def create
    user = holder_of_email

    if user && !user.abandoned_signup?
      redirect_to login_path, alert: "An account already exists with that email. Sign in instead."
    else
      remember_signup register(user)
      redirect_to registration_path
    end
  end

  # Corrects the address of a signup that is still waiting for its email.
  def update
    holder = holder_of_email

    if holder && holder != @signup && !holder.abandoned_signup?
      redirect_to registration_path, alert: "An account already exists with that email. Sign in instead."
    else
      User.transaction do
        holder.destroy! if holder && holder != @signup
        # The link already sent went to the old address, and must not confirm this one.
        @signup.magic_links.destroy_all
        @signup.update!(email: email, unconfirmed_email: nil)
      end
      identify_user(@signup)
      send_confirmation(@signup)
      redirect_to registration_path, notice: "Sent to the new address."
    end
  end

  def resend
    send_confirmation(@signup)
    redirect_to registration_path, notice: "Sent again."
  end

  private
    def require_signup
      id, salt = session[:signup]
      @signup = User.find_by(id: id) if id

      if @signup.nil? || @signup.password_salt != salt
        redirect_to signup_path
      elsif @signup.confirmed?
        session.delete(:signup)
        redirect_to login_path, notice: "Your email is confirmed. Sign in to continue."
      end
    end

    def retry_path
      action_name == "create" ? signup_path : registration_path
    end

    def refuse_signup_surge
      Rails.logger.error("[signup] More than #{SITE_HOURLY_LIMIT} signups this hour, refusing more")
      redirect_to retry_path, alert: "We’re getting a lot of signups right now. Please try again in an hour."
    end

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

      send_confirmation(user)
      user
    end

    def send_confirmation(user)
      ConfirmationMailer.email_confirmation(user, MagicLink.issue_for(user)).deliver_later
    end

    def holder_of_email
      User.find_by(email: email) || User.find_by(unconfirmed_email: email)
    end

    def registration_params
      params.expect(user: %i[ name email password ])
    end

    def email
      return @signup.email if action_name == "resend"

      User.normalize_value_for(:email, params.expect(user: [ :email ])[:email])
    end
end
