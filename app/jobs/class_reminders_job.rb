class ClassRemindersJob < ApplicationJob
  REMINDER_WINDOW = 15.minutes

  def perform
    return unless PushSubscription.configured?

    now = Time.current
    cutoff = now + REMINDER_WINDOW

    due_subscriptions.find_in_batches do |batch|
      user_ids = batch.map { |subscription| subscription.session.user_id }.uniq
      periods_by_user = ExamPeriod.where(user_id: user_ids)
        .active_or_upcoming_on(now.to_date - 1.day)
        .order(:starts_on)
        .group_by(&:user_id)
      due_by_user = {}

      batch.each do |subscription|
        user = subscription.session.user
        due_courses = due_by_user.fetch(user.id) do
          due_by_user[user.id] = due_courses_for(user, now: now, cutoff: cutoff, periods: periods_by_user[user.id])
        end

        due_courses.each do |course_id, starts_at_iso|
          ClassReminderDeliveryJob.perform_later(subscription.id, course_id, starts_at_iso)
        end
      end
    end

    ClassReminderDelivery.where(starts_at: ...1.day.ago).delete_all
  end

  private
    def due_courses_for(user, now:, cutoff:, periods:)
      local_today = now.in_time_zone(Time.find_zone!(user.study_timezone)).to_date
      exam_period = Array(periods).select { |period| period.break_ends_on > local_today }.last
      clock = StudyClock.new(user, now: now, today: local_today, exam_period: exam_period)

      # Courses without a class time have no next meeting; skip building one.
      user.courses.select { |course| course.class_time.present? }.filter_map do |course|
        starts_at = ClassMeetings.new(course, clock: clock).next_at
        [ course.id, starts_at.iso8601 ] if starts_at && starts_at <= cutoff
      end
    end

    def due_subscriptions
      PushSubscription
        .joins(session: { user: :courses })
        .merge(Session.active)
        .where.not(courses: { class_time: [ nil, "" ] })
        .includes(session: { user: :courses })
        .distinct
    end
end
