class PasswordResetsController < ApplicationController
  skip_before_action :authenticate
  rate_limit to: 5, within: 15.minutes, only: :create, with: -> { redirect_to new_password_reset_path, alert: "Please wait before requesting another reset email." }

  before_action :find_user, only: %i[ edit update ]

  def new
  end

  def create
    if (user = User.find_by(email: email))
      PasswordResetMailer.password_reset(user, user.password_reset_token).deliver_later
    end

    redirect_to login_path, notice: "If that email is registered, you’ll receive a password reset link shortly."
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
