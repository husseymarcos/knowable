class PushSubscription < ApplicationRecord
  belongs_to :session
  has_many :class_reminder_deliveries, dependent: :delete_all
  has_many :exam_period_reminder_deliveries, dependent: :delete_all
  validates :endpoint, presence: true, uniqueness: true, length: { maximum: 2048 }
  validate :valid_push_service
  validate :valid_keys

  def self.configured? = ENV["VAPID_PUBLIC_KEY"].present? && ENV["VAPID_PRIVATE_KEY"].present?

  def deliver_class_reminder!(course, starts_at)
    return unless ClassReminderDelivery.claim(push_subscription: self, course: course, starts_at: starts_at)

    begin
      WebPush.payload_send(
        endpoint: endpoint, p256dh: p256dh, auth: auth,
        message: { title: "Your next class", body: "#{course.name} starts at #{starts_at.strftime('%-I:%M %p')}", url: "/courses/#{course.id}", tag: "class-#{course.id}-#{starts_at.to_i}" }.to_json,
        vapid: { subject: "mailto:hello@knowablestudy.com", public_key: ENV.fetch("VAPID_PUBLIC_KEY"), private_key: ENV.fetch("VAPID_PRIVATE_KEY") },
        ttl: [(starts_at - Time.current).to_i, 0].max, open_timeout: 5, read_timeout: 5, ssl_timeout: 5
      )
    rescue WebPush::ExpiredSubscription, WebPush::InvalidSubscription
      ClassReminderDelivery.release(push_subscription: self, course: course, starts_at: starts_at)
      destroy!
    rescue StandardError
      ClassReminderDelivery.release(push_subscription: self, course: course, starts_at: starts_at)
      raise
    end
  end

  def deliver_exam_period_reminder!(kind, on:)
    reminder = ExamPeriod::Reminder.new(session.user, kind: kind, on: on)
    return unless reminder.deliverable?
    return unless ExamPeriodReminderDelivery.claim(push_subscription: self, kind: reminder.kind, remind_on: reminder.on)

    begin
      WebPush.payload_send(
        endpoint: endpoint, p256dh: p256dh, auth: auth,
        message: { title: reminder.title, body: reminder.body, url: reminder.url, tag: reminder.tag }.to_json,
        vapid: { subject: "mailto:hello@knowablestudy.com", public_key: ENV.fetch("VAPID_PUBLIC_KEY"), private_key: ENV.fetch("VAPID_PRIVATE_KEY") },
        ttl: reminder.ttl, open_timeout: 5, read_timeout: 5, ssl_timeout: 5
      )
    rescue WebPush::ExpiredSubscription, WebPush::InvalidSubscription
      ExamPeriodReminderDelivery.release(push_subscription: self, kind: reminder.kind, remind_on: reminder.on)
      destroy!
    rescue StandardError
      ExamPeriodReminderDelivery.release(push_subscription: self, kind: reminder.kind, remind_on: reminder.on)
      raise
    end
  end

  private
    def valid_push_service
      uri = URI.parse(endpoint.to_s)
      allowed = %w[fcm.googleapis.com updates.push.services.mozilla.com web.push.apple.com]
      errors.add(:endpoint, "is not a supported browser push service") unless uri.scheme == "https" && uri.port == 443 && uri.userinfo.nil? && allowed.include?(uri.host)
    rescue URI::InvalidURIError
      errors.add(:endpoint, "is invalid")
    end

    def valid_keys
      { p256dh: 65, auth: 16 }.each do |attribute, size|
        value = public_send(attribute).to_s
        valid = value.match?(/\A[A-Za-z0-9_-]+={0,2}\z/) && Base64.urlsafe_decode64(value).bytesize == size
        errors.add(attribute, "is invalid") unless valid
      rescue ArgumentError
        errors.add(attribute, "is invalid")
      end
    end
end
