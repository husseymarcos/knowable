module Generatable
  extend ActiveSupport::Concern

  STALE_AFTER = 10.minutes
  USER_ERROR_MESSAGE = "Nova couldn’t finish this. Please retry.".freeze
  GENERIC_ERROR_MESSAGE = "Something went wrong while Nova was preparing this. Please retry.".freeze

  class UserError < RuntimeError; end

  included do
    class_attribute :generation_queue, instance_writer: false, default: :default

    after_create_commit :generate_later

    scope :needs_attention, -> {
      where(status: :error).or(where.not(status: :ready).where(updated_at: ...STALE_AFTER.ago))
    }
  end

  # The status a surface actually shows for a raw generation status: ready
  # stays ready, an error or a generation stuck in flight past STALE_AFTER
  # needs attention (with no write), and everything else is still preparing.
  # Polling signatures and tiles agree by sharing this one classification.
  def self.effective_status(status, updated_at, now: Time.current)
    case status.to_s
    when "ready" then "ready"
    when "error" then "needs_attention"
    else
      if %w[pending generating processing].include?(status.to_s) && updated_at.present? && updated_at < now - STALE_AFTER
        "needs_attention"
      else
        "preparing"
      end
    end
  end

  def effective_status(now: Time.current) = Generatable.effective_status(status, updated_at, now: now)

  def in_flight? = !ready? && !error?

  def needs_attention?
    error? || (!ready? && updated_at.present? && updated_at < STALE_AFTER.ago)
  end

  def retry_later
    return false unless self.class.needs_attention.exists?(id: id)

    update!(status: :pending, error_message: nil)
    generate_later
    true
  end

  def run!(working_status)
    return if ready?

    token = SecureRandom.uuid
    claimed = self.class.where(id: id, status: :pending)
      .update_all(status: working_status, generation_token: token, updated_at: Time.current)
    return if claimed.zero?

    reload
    @generation_token = token
    @generation_status = working_status.to_s
    yield
  rescue StandardError => error
    report(error)
    failed = self.class.where(id: id, generation_token: token, status: working_status)
      .update_all(status: :error, error_message: message_for(error), updated_at: Time.current)
    if failed.positive?
      reload
      generation_failed!
    end
    raise
  ensure
    @generation_token = nil
    @generation_status = nil
  end

  def publish!(&block)
    with_lock do
      return false unless owns_generation?

      block&.call
      update!(status: :ready, error_message: nil)
      true
    end
  end

  def fail!(error)
    report(error)
    update_columns(status: :error, error_message: message_for(error), updated_at: Time.current)
  end

  def prepare_transient_retry!
    update_columns(status: :pending, error_message: nil, updated_at: Time.current)
  end

  def generate_later
    owner = generation_owner
    if owner && (message = Ai::Budget.new(owner).reserve)
      update_columns(status: :error, error_message: message, updated_at: Time.current)
      return
    end

    GenerateJob.set(queue: generation_queue).perform_later(self)
  end

  private
    def generation_failed!; end

    def generation_owner
      if respond_to?(:course)
        course&.user
      elsif respond_to?(:learning_path)
        learning_path&.course&.user
      elsif respond_to?(:lesson)
        lesson&.course&.user
      end
    end

    def owns_generation?
      generation_token.present? && generation_token == @generation_token && status == @generation_status
    end

    def report(error)
      Rails.error.report(error) unless user_safe_error?(error)
    end

    def message_for(error)
      return error.message.presence || USER_ERROR_MESSAGE if user_safe_error?(error)

      GENERIC_ERROR_MESSAGE
    end

    def user_safe_error?(error)
      error.is_a?(UserError) || error.is_a?(StudyDocument::InvalidContent)
    end
end
