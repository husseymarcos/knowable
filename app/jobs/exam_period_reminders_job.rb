# Finds subscriptions whose local hour is the morning or exam-eve window and
# fans out one delivery per subscription. Each kind is claimed once per local day.
class ExamPeriodRemindersJob < ApplicationJob
  RETENTION = 30.days

  def perform
    return unless PushSubscription.configured?

    now = Time.current

    due_subscriptions(now).find_in_batches do |batch|
      reminders_by_user = {}
      candidates = []

      batch.each do |subscription|
        user = subscription.session.user
        reminder = reminders_by_user.fetch(user.id) do
          reminders_by_user[user.id] = deliverable_reminder_for(user, now: now)
        end
        candidates << [ subscription, reminder ] if reminder
      end

      next if candidates.empty?

      delivered = delivered_keys(candidates)
      candidates.each do |subscription, reminder|
        next if delivered.include?([ subscription.id, reminder.kind, reminder.on ])

        ExamPeriodReminderDeliveryJob.perform_later(subscription.id, reminder.kind, reminder.on.iso8601)
      end
    end

    ExamPeriodReminderDelivery.where(remind_on: ...RETENTION.ago.to_date).delete_all
  end

  private
    def due_subscriptions(now)
      PushSubscription
        .joins(session: { user: :exam_periods })
        .merge(Session.active)
        .merge(ExamPeriod.active_or_upcoming_on(now.to_date - 1.day))
        .includes(session: :user)
        .distinct
    end

    def deliverable_reminder_for(user, now:)
      clock = StudyClock.new(user, now: now)
      kind = kind_for(clock.now.hour)
      return unless kind

      reminder = ExamPeriod::Reminder.new(user, kind: kind, on: clock.today)
      reminder if reminder.deliverable?
    end

    def delivered_keys(candidates)
      subscription_ids = candidates.map { |subscription, _| subscription.id }
      dates = candidates.map { |_, reminder| reminder.on }.uniq
      ExamPeriodReminderDelivery
        .where(push_subscription_id: subscription_ids, remind_on: dates)
        .pluck(:push_subscription_id, :kind, :remind_on)
        .to_set
    end

    def kind_for(hour)
      return "morning" if hour == ExamPeriod::Reminder::MORNING_HOUR
      "exam_eve" if hour == ExamPeriod::Reminder::EXAM_EVE_HOUR
    end
end
