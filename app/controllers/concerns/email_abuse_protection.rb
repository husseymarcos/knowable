# Guards the public forms that send email to whatever address is typed in. Declare it after the
# per-IP limit. Order matters: the bot check runs first, so a bot cannot use up the limits of the
# address it targets, or the site's.
module EmailAbuseProtection
  extend ActiveSupport::Concern

  class_methods do
    # The including controller defines `email`, the normalized address from the form.
    def protect_email_form(retry_path:, per_address:, within:, limited:)
      before_action(only: :create) do
        unless Turnstile.human?(params[Turnstile::FIELD], remote_ip: request.remote_ip)
          redirect_to public_send(retry_path), alert: "We couldn’t check that you’re human. Please try again."
        end
      end

      rate_limit to: per_address, within: within, only: :create, name: "address",
        by: -> { Digest::SHA256.hexdigest(email.to_s) }, store: ApplicationController::RATE_LIMIT_STORE, with: limited
    end
  end
end
