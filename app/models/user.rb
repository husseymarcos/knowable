class User < ApplicationRecord
  include ScheduleInput
  class CourseLimitExceeded < StandardError; end

  normalizes :email, with: ->(email) { email.strip.downcase }
  normalizes :unconfirmed_email, with: ->(email) { email.strip.downcase }
  has_secure_password
  has_one :billing_customer, class_name: "Billing::Customer", as: :owner, dependent: :destroy, inverse_of: :owner

  has_one_attached :avatar
  has_many :sessions, dependent: :destroy
  has_many :magic_links, dependent: :destroy
  has_many :courses, dependent: :destroy
  has_many :exam_periods, dependent: :destroy
  has_many :dismissals, dependent: :delete_all
  has_many :materials, through: :courses
  has_many :summaries, through: :courses
  has_many :learning_paths, through: :courses
  has_many :study_sessions, through: :learning_paths
  has_many :lessons, through: :study_sessions

  validates :study_minutes, numericality: { only_integer: true, greater_than_or_equal_to: 5, less_than_or_equal_to: 240 }
  validate :valid_study_availability
  schedule_inputs %w[study_minutes study_days study_timezone], owner: -> { self }, on: :update, destroy: false

  scope :weekly_recap_subscribers, -> { where(weekly_recap_enabled: true).where.not(email_confirmed_at: nil).joins(:courses).distinct }

  validates :email, presence: true, uniqueness: true, format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :unconfirmed_email, format: { with: URI::MailTo::EMAIL_REGEXP }, allow_nil: true
  validates :name, presence: true, on: :create
  validates :password, length: { minimum: 8 }, allow_nil: true
  validate :acceptable_avatar, if: -> { avatar.attached? }
  validate :unconfirmed_email_available, if: -> { unconfirmed_email.present? }

  def self.deliver_weekly_recaps
    return unless Date.current.monday?

    weekly_recap_subscribers.find_each { |user| WeeklyRecapMailer.recap(user).deliver_later }
  end

  def confirmed?
    email_confirmed_at?
  end

  def confirmation_email
    unconfirmed_email.presence || email
  end

  def confirm_email!
    if unconfirmed_email.present?
      update!(email: unconfirmed_email, unconfirmed_email: nil, email_confirmed_at: Time.current)
    else
      update_column(:email_confirmed_at, Time.current)
    end
  end

  # An address someone typed at signup but never proved is theirs, so another signup may take it.
  def abandoned_signup?
    !confirmed? && sessions.none?
  end

  def paid_subscriptions
    subscriptions = Billing::Subscription.where(customer_id: Billing::Customer.where(owner: self).select(:id))
    subscriptions.active.or(subscriptions.on_grace_period.where(status: "canceled"))
  end

  def pro?
    return @pro if defined?(@pro)

    @pro = paid_subscriptions.exists?
  end

  def reload(options = nil)
    remove_instance_variable(:@pro) if defined?(@pro)
    super
  end

  def plan = Plan.new(tier: pro? ? :pro : :free)

  def can_create_course?(current: nil)
    plan.allows?(:courses, current: current || courses.count)
  end

  def can_create_summary?(course)
    plan.allows?(:summaries, current: course.summaries.count)
  end

  def avatar_present?
    avatar.attachment&.persisted?
  end

  def initials
    name.to_s.split.first(2).map { |part| part[0] }.join.upcase.presence || "?"
  end

  def posthog_distinct_id
    email
  end

  def posthog_properties
    { email: email, name: name, is_pro: pro?, date_joined: created_at&.iso8601 }
  end

  def create_course!(attributes, files: [])
    result = nil
    course = with_lock do
      raise CourseLimitExceeded unless can_create_course?

      created = courses.create!(attributes)
      result = Material::Intake.new(created).submit(files)
      raise ActiveRecord::Rollback unless result.accepted?
      created
    end

    [ course, result ]
  end

  def change_settings(attributes, current_session:)
    params = attributes.to_h.with_indifferent_access
    email_changing = email_changing?(params)
    password_changing = params[:password].present?

    return false unless authorized?(params, email_changing: email_changing, password_changing: password_changing)

    if email_changing
      params[:unconfirmed_email] = self.class.normalize_value_for(:email, params.delete(:email))
    end
    params[:password_confirmation] ||= "" if password_changing
    return false unless update(params.except(:current_password))

    confirm_new_email if email_changing
    revoke_other_sessions(current_session) if password_changing

    settings_result(email_changing, password_changing)
  end

  private
    def email_changing?(params)
      params[:email].present? && self.class.normalize_value_for(:email, params[:email]) != email
    end

    def authorized?(params, email_changing:, password_changing:)
      return true unless email_changing || password_changing
      return true if authenticate(params[:current_password])

      errors.add(:current_password, "is incorrect")
      false
    end

    def revoke_other_sessions(current_session)
      sessions.where.not(id: current_session.id).destroy_all
    end

    def settings_result(email_changing, password_changing)
      return :email_changed if email_changing
      return :password_changed if password_changing

      :saved
    end

    def valid_study_availability
      errors.add(:study_timezone, "is unknown") unless ActiveSupport::TimeZone[study_timezone]
      errors.add(:study_days, "must contain weekdays numbered 0–6") unless study_days.is_a?(Array) && study_days.any? && study_days.all? { |day| day.is_a?(Integer) && day.between?(0, 6) }
    end

    def acceptable_avatar
      acceptable_types = %w[ image/jpeg image/png image/webp ]
      errors.add(:avatar, "must be a JPEG, PNG, or WebP image") unless acceptable_types.include?(avatar.blob.content_type)
      errors.add(:avatar, "must be smaller than 2MB") if avatar.blob.byte_size > 2.megabytes
    end

    def confirm_new_email
      magic_links.destroy_all
      ConfirmationMailer.email_confirmation(self, MagicLink.issue_for(self)).deliver_later
    end

    def unconfirmed_email_available
      taken = self.class.where.not(id: id)
        .where("email = :email OR unconfirmed_email = :email", email: unconfirmed_email)
        .exists?
      errors.add(:unconfirmed_email, "is already taken") if taken
    end
end
