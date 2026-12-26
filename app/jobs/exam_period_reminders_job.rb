# Finds subscriptions whose local hour is the morning or exam-eve window and
# fans out one delivery per subscription. Each kind is claimed once per local day.
class ExamPeriodRemindersJob < ApplicationJob
  RETENTION = 30.days

  def perform
    return unless PushSubscription.configured?

    now = Time.current

    due_subscriptions(now).find_in_batches do |batch|
      # The slot (kind + local date) needs only the student's clock, so check
      # already-delivered rows before paying for the deliverable? computation.
      slots_by_user = {}
      candidates = []

      batch.each do |subscription|
        user = subscription.session.user
        slot = slots_by_user.fetch(user.id) do
          slots_by_user[user.id] = reminder_slot_for(user, now: now)
        end
        candidates << [ subscription, user, slot ] if slot
      end

      next if candidates.empty?

      delivered = delivered_keys(candidates)
      deliverable_by_user = {}
      candidates.each do |subscription, user, (kind, on)|
        next if delivered.include?([ subscription.id, kind, on ])

        reminder = deliverable_by_user.fetch(user.id) do
          deliverable_by_user[user.id] = deliverable_reminder_for(user, kind: kind, on: on)
        end
        ExamPeriodReminderDeliveryJob.perform_later(subscription.id, reminder.kind, reminder.on.iso8601) if reminder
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

    def reminder_slot_for(user, now:)
      clock = StudyClock.new(user, now: now)
      kind = kind_for(clock.now.hour)
      [ kind, clock.today ] if kind
    end

    def deliverable_reminder_for(user, kind:, on:)
      reminder = ExamPeriod::Reminder.new(user, kind: kind, on: on)
      reminder if reminder.deliverable?
    end

    def delivered_keys(candidates)
      subscription_ids = candidates.map { |subscription, _, _| subscription.id }
      dates = candidates.map { |_, _, (_, on)| on }.uniq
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
