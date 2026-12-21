class ConfirmationMailer < ApplicationMailer
  def email_confirmation(user, token)
    @user = user
    @url = magic_link_url(token)
    mail(to: user.confirmation_email, subject: "Confirm your Knowable email")
  end
end
