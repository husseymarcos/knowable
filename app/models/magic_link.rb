require "digest"

class MagicLink < ApplicationRecord
  LIFETIME = 15.minutes

  belongs_to :user

  # How long "Send it again" waits after an email.
  RESEND_WAIT = 30.seconds

  def self.resend_wait_for(user)
    last = user.magic_links.maximum(:created_at)
    last ? (last + RESEND_WAIT - Time.current).ceil.clamp(0, RESEND_WAIT.to_i) : 0
  end

  def self.issue_for(user)
    token = SecureRandom.urlsafe_base64(32)
    create!(user: user, token_digest: digest(token), expires_at: LIFETIME.from_now)
    token
  end

  def self.find_usable(token)
    link = find_by(token_digest: digest(token.to_s))
    link if link&.usable?
  end

  def self.consume(token)
    link = find_usable(token)
    return unless link

    link.with_lock do
      return if link.used_at? || link.expires_at <= Time.current

      link.update!(used_at: Time.current)
      link.user
    end
  end

  def usable?
    used_at.nil? && expires_at > Time.current
  end

  def self.digest(token)
    Digest::SHA256.hexdigest(token)
  end
  private_class_method :digest
end
