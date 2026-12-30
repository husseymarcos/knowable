class PasswordResetsController < ApplicationController
  include EmailAbuseProtection

  skip_before_action :authenticate
  rate_limit to: 5, within: 15.minutes, only: :create, with: -> { redirect_to new_password_reset_path, alert: "Please wait before requesting another reset email." }
  # Same answer as a sent email: a different one would reveal that someone else asked.
  protect_email_form retry_path: :new_password_reset_path, per_address: 3, within: 1.hour, limited: :confirm_request

  before_action :find_user, only: %i[ edit update ]

  def new
  end

  def create
    if (user = User.find_by(email: email))
      PasswordResetMailer.password_reset(user, user.password_reset_token).deliver_later
    end

    confirm_request
  end

  def edit
  end

  def update
    if @user.update(password_params)
      @user.sessions.destroy_all
      redirect_to login_path, notice: "Your password has been reset. Sign in with your new password."
    else
      render :edit, status: :unprocessable_content
    end
  end

  private
    def confirm_request
      redirect_to login_path, notice: "If that email is registered, you’ll receive a password reset link shortly."
    end

    def find_user
      @user = User.find_by_password_reset_token(params.expect(:token))
      redirect_to new_password_reset_path, alert: "That password reset link is invalid or expired." unless @user
    end

    def email
      User.normalize_value_for(:email, params.expect(:email))
    end

    def password_params
      params.expect(user: %i[ password password_confirmation ])
    end
end
