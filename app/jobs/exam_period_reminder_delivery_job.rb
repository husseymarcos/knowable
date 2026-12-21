class ExamPeriodReminderDeliveryJob < ApplicationJob
  queue_as :reminders

  def perform(push_subscription_id, kind, remind_on)
    subscription = PushSubscription.find_by(id: push_subscription_id)
    return unless subscription

    subscription.deliver_exam_period_reminder!(kind, on: Date.iso8601(remind_on))
  rescue WebPush::ResponseError, IOError, Timeout::Error => error
    Rails.logger.warn("Exam period reminder delivery failed for subscription #{push_subscription_id}: #{error.class}")
  end
end
