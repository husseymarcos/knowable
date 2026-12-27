class SettingsController < ApplicationController
  def show
  end

  def update
    if result = Current.user.change_settings(settings_params, current_session: Current.session)
      redirect_to settings_path, notice: update_notice(result)
    else
      @open_disclosure = submitted_disclosure
      render :show, status: :unprocessable_content
    end
  end

  private
    # The email and password forms submit disjoint fields, so the failed
    # form's disclosure can reopen on its own instead of both opening.
    def submitted_disclosure
      submitted = params[:user] || {}
      if submitted.key?(:password) || submitted.key?(:password_confirmation)
        "password"
      elsif submitted.key?(:email)
        "email"
      end
    end

    def settings_params
      params.expect(user: %i[ name avatar email current_password password password_confirmation weekly_recap_enabled ])
    end

    def update_notice(result)
      case result
      when :email_changed then "Check your new email to confirm the change."
      when :password_changed then "Password changed."
      else "Settings saved."
      end
    end
end
