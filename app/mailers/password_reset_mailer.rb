class PasswordResetMailer < ApplicationMailer
  def password_reset(user, token)
    @user = user
    @url = edit_password_reset_url(token: token)
    mail(to: user.email, subject: "Reset your Knowable password")
  end
end
