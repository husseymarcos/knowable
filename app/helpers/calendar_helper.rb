module CalendarHelper
  def calendar_filter_params
    { course_id: @calendar.filter_course&.id, event_type: @calendar.event_type }.compact
  end

  # Typed events for one grid day, exams first so they survive the two-chip limit.
  def calendar_day_events(calendar, date)
    exams = calendar.exams_by_date.fetch(date, []).map { |record| { kind: :exam, record: record } }
    classes = calendar.classes_by_date.fetch(date, []).map { |record| { kind: :class, record: record } }
    sessions = calendar.topics_by_date.fetch(date, []).map { |record| { kind: :topic, record: record } }
    exams + classes + sessions
  end

  # One line under the title, the same shape as Today's Nova line.
  def calendar_month_line(calendar)
    lessons = calendar.summary_lessons
    exams = calendar.summary_exams
    minutes = calendar.summary_minutes
    classes = calendar.summary_classes
    month = calendar.month.strftime("%B")

    if lessons.zero? && exams.zero?
      classes.positive? ? "Weekly classes in #{month}. No lessons or exams yet." : "Nothing scheduled in #{month} yet. Add an exam or a class."
    else
      "#{pluralize(lessons, 'lesson')}, #{pluralize(exams, 'exam')} and about #{minutes} minutes of study in #{month}."
    end
  end
end
