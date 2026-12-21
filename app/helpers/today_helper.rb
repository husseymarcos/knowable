module TodayHelper
  SETUP_ACTIONS = {
    plan_error: { title: "Your study plan needs attention", detail: "Open the course to try again", button: "Open", tab: nil },
    add_coursework: { title: "Add your coursework", detail: "Nova builds lessons from it", button: "Add", tab: "materials" },
    more_coursework: { title: "Add your latest coursework", detail: "You’ve finished every planned lesson", button: "Add", tab: "materials" },
    add_exam: { title: "Add an exam date", detail: "Your plan adjusts around it", button: "Add", tab: "exams" },
    add_class_times: { title: "Add your class times", detail: "See your next class here", button: "Add", tab: "details" }
  }.freeze

  def next_action_title(action)
    case action.kind
    when :get_ahead then "Get ahead: #{action.session.topic}"
    when :practice then "Practice: #{action.session.topic}"
    else SETUP_ACTIONS.fetch(action.kind).fetch(:title)
    end
  end

  def next_action_detail(action)
    return "#{action.course.name} · #{action.session.minutes} min" if action.session

    "#{action.course.name} · #{SETUP_ACTIONS.fetch(action.kind).fetch(:detail)}"
  end

  def next_action_button(action)
    return button_to("Start", start_study_session_path(action.session), class: "btn secondary", aria: { label: "Start #{action.session.topic}" }) if action.session

    setup = SETUP_ACTIONS.fetch(action.kind)
    path = setup[:tab] ? course_path(action.course, tab: setup[:tab]) : course_path(action.course)
    link_to setup[:button], path, class: "btn secondary", aria: { label: "#{setup[:button]}: #{next_action_title(action)}, #{action.course.name}" }
  end

  def next_step_reason(session, exam_period: nil, today: study_today)
    if exam_period && (exam = exam_period.next_exam_for(session, on: today))
      return t("study.exam_period.reason_#{session.purpose}", course: exam.course.name, timing: exam_timing(exam, today: today))
    end

    milestone = session.milestone
    return milestone["reason"] if session.purpose == "learn" && milestone["reason"].present?

    { "learn" => "Explore the ideas and check your understanding.", "practice" => "Put what you know into practice.", "review" => "Refresh what you’ve learned." }.fetch(session.purpose)
  end

  def exam_timing(exam, today: study_today)
    days = (exam.date - today).to_i
    case days
    when 0 then t("study.exam_period.timing_today")
    when 1 then t("study.exam_period.timing_tomorrow")
    when -1 then t("study.exam_period.timing_yesterday")
    when 2.. then t("study.exam_period.timing_in_days", count: days)
    else t("study.exam_period.timing_days_ago", count: -days)
    end
  end

  def exam_pace_label(pace)
    t("study.exam_period.pace_#{pace}")
  end

  def exam_day_heading(exams)
    exams.size == 1 ? t("study.exam_period.exam_day_heading_one", title: exams.first.title) : t("study.exam_period.exam_day_heading_many")
  end

  def exam_day_line(exams)
    return t("study.exam_period.exam_day_line_many", count: exams.size) unless exams.one?

    exam = exams.first
    return t("study.exam_period.exam_day_line_none") unless exam.topics_total.positive?

    t("study.exam_period.exam_day_line_one", done: exam.topics_done, total: exam.topics_total)
  end

  def hours_label(minutes)
    hours = (minutes / 60.0).round(1)
    "#{hours.to_i == hours ? hours.to_i : hours}h"
  end

  def rescheduled?(session)
    original = session.original_scheduled_on
    original && session.scheduled_on && original != session.scheduled_on
  end

  # The sidebar and Today's phone layout show the same card, so it is built once per request.
  def week_card
    @week_card ||= WeekCard.new(Current.user, today: study_today, study_day: @study_day)
  end

  def time_of_day = study_clock.time_of_day

  def greeting
    salutation = { morning: "Good morning", afternoon: "Good afternoon", evening: "Good evening", night: "Still up" }.fetch(time_of_day)
    [ salutation, Current.user.name.to_s.split.first.presence ].compact.join(", ")
  end

  # Nova's picture changes with the hour, cheers once the day is done and celebrates a free day.
  def nova_pose(done: false, rest: false)
    return "breakthrough" if done
    return "celebrate" if rest

    { morning: "curious", afternoon: "puzzle" }.fetch(time_of_day, "planner")
  end

  # Nova states facts and reassures. Never guilt, never streaks.
  def nova_day_line(study_day)
    sessions = study_day.sessions
    left = sessions.reject(&:completed?)
    return "Nothing planned. Enjoy the space." if sessions.empty?
    return "That’s everything. Go rest, you’ve earned it." if left.empty?
    return "It’s late. Your plan moves with you, so tomorrow is fine too." if study_day.date == study_day.today && time_of_day == :night

    done = sessions.size - left.size
    minutes = left.sum(&:minutes)
    return "#{pluralize(done, 'lesson')} down. About #{minutes} minutes to go." if done.positive?

    "#{pluralize(left.size, 'lesson')}, about #{minutes} minutes."
  end

  def nova_course_line(progress)
    return "Your first lesson is a small one. I’ll be in there with you." if progress.completed.zero?
    return "Every lesson done. I’m proud of you." if progress.all_completed?
    return "#{progress.completed} down. One short lesson at a time." if progress.percent < 50

    "#{progress.percent == 50 ? "You’re halfway" : "You’re past halfway"}. The rest builds on what you already know."
  end

  def relative_day(date, today: study_today)
    return "Unscheduled" unless date

    case (date - today).to_i
    when 0 then "Today"
    when 1 then "Tomorrow"
    when -1 then "Yesterday"
    else date.strftime("%a, %b %-d")
    end
  end

  def days_until(date, today: study_today)
    days = (date - today).to_i
    days.zero? ? "today" : "in #{pluralize(days, 'day')}"
  end

  def study_clock = Current.study_clock

  def study_today = study_clock.today

  def lesson_title(session) = session.lesson_card&.title.presence || session.topic
end
