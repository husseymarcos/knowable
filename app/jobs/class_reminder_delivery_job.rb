class ClassReminderDeliveryJob < ApplicationJob
  queue_as :reminders

  def perform(push_subscription_id, course_id, starts_at)
    subscription = PushSubscription.find_by(id: push_subscription_id)
    course = Course.find_by(id: course_id)
    return unless subscription && course
    starts_at = Time.iso8601(starts_at)
    clock = StudyClock.new(subscription.session.user)
    return if clock.classes_paused?(clock.date_of(starts_at))

    subscription.deliver_class_reminder!(course, starts_at)
  rescue WebPush::ResponseError, IOError, Timeout::Error => error
    Rails.logger.warn("Class reminder delivery failed for subscription #{push_subscription_id}: #{error.class}")
  end
end
