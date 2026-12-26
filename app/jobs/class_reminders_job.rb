class ClassRemindersJob < ApplicationJob
  REMINDER_WINDOW = 15.minutes
  BATCH_SIZE = 1000

  def perform
    return unless PushSubscription.configured?

    now = Time.current
    cutoff = now + REMINDER_WINDOW

    # Rows are plucked instead of instantiating every subscription, session,
    # and user on every minute this runs; only candidate courses' owners are
    # loaded as records below.
    PushSubscription.in_batches(of: BATCH_SIZE) do |batch|
      rows = batch.merge(due_subscriptions).distinct
        .pluck(Arel.sql("push_subscriptions.id"), Arel.sql("sessions.user_id"), Arel.sql("users.study_timezone"))
      next if rows.empty?

      timezone_by_user_id = rows.to_h { |_subscription_id, user_id, timezone| [ user_id, timezone ] }
      courses_by_user = timed_courses_by_user(timezone_by_user_id, now: now)
      next if courses_by_user.empty?

      due_by_user = due_courses_by_user(courses_by_user, now: now, cutoff: cutoff)
      rows.each do |subscription_id, user_id, _timezone|
        Array(due_by_user[user_id]).each do |course_id, starts_at_iso|
          ClassReminderDeliveryJob.perform_later(subscription_id, course_id, starts_at_iso)
        end
      end
    end

    ClassReminderDelivery.where(starts_at: ...1.day.ago).delete_all
  end

  private
    def due_courses_by_user(courses_by_user, now:, cutoff:)
      user_ids = courses_by_user.keys
      users_by_id = User.where(id: user_ids).index_by(&:id)
      periods_by_user = ExamPeriod.where(user_id: user_ids)
        .active_or_upcoming_on(now.to_date - 1.day)
        .order(:starts_on)
        .group_by(&:user_id)

      courses_by_user.to_h do |user_id, courses|
        [ user_id, due_courses_for(users_by_id.fetch(user_id), now: now, cutoff: cutoff, periods: periods_by_user[user_id], courses: courses) ]
      end
    end

    # A class is due only when it starts within the reminder window, which
    # reaches at most into tomorrow local time, so only today's and tomorrow's
    # meetings need checking instead of searching a week of meetings for every
    # course. Classes are paused for the whole scan when they are paused today,
    # matching ClassMeetings#next_at.
    def due_courses_for(user, now:, cutoff:, periods:, courses:)
      zone = Time.find_zone!(user.study_timezone)
      local_today = now.in_time_zone(zone).to_date
      exam_period = Array(periods).select { |period| period.break_ends_on > local_today }.last
      clock = StudyClock.new(user, now: now, today: local_today, exam_period: exam_period)
      return [] if clock.classes_paused?(local_today)

      Array(courses).filter_map do |course_id, class_days, class_time|
        hour, minute = class_time.split(":").map(&:to_i)
        starts_at = [ local_today, local_today + 1 ].filter_map { |date|
          next unless class_days.include?(date.wday)

          starts = zone.local(date.year, date.month, date.day, hour, minute)
          starts if starts > now && starts <= cutoff
        }.min
        [ course_id, starts_at.iso8601 ] if starts_at
      end
    end

    # Courses that can start inside the reminder window, grouped by user, read
    # as plain rows. Matching the window's local clock times in SQL (at most
    # one string per minute the window reaches into, per timezone) means the
    # other courses are never read; due_courses_for makes the exact decision
    # among these candidates.
    def timed_courses_by_user(timezone_by_user_id, now:)
      timezone_by_user_id.group_by { |_user_id, timezone| timezone }.each_with_object({}) do |(timezone, pairs), by_user|
        Course.where(user_id: pairs.map(&:first), class_time: window_time_strings(now, timezone))
          .pluck(:user_id, :id, :class_days, :class_time)
          .each { |user_id, id, days, time| (by_user[user_id] ||= []) << [ id, days, time ] }
      end
    end

    def window_time_strings(now, timezone)
      local_now = now.in_time_zone(Time.find_zone!(timezone))
      first_minute = local_now.hour * 60 + local_now.min
      (1..REMINDER_WINDOW.in_minutes.to_i).map { |offset|
        minute = (first_minute + offset) % (24 * 60)
        format("%02d:%02d", minute / 60, minute % 60)
      }.uniq
    end

    def due_subscriptions
      PushSubscription
        .joins(session: { user: :courses })
        .merge(Session.active)
        .where.not(courses: { class_time: [ nil, "" ] })
    end
end
