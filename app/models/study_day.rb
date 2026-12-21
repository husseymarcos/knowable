class StudyDay
  RECENT_LIMIT = 3
  NEXT_ACTIONS_LIMIT = 4
  ACTION_PRIORITY = %i[plan_error add_coursework more_coursework add_exam add_class_times].freeze
  private_constant :ACTION_PRIORITY

  Recall = Data.define(:lesson, :index, :question, :answer)
  # A day of the two calendar weeks around today: whether lessons are planned or all done, and any exam.
  CalendarDay = Data.define(:date, :status, :exam)
  # What an empty day points to instead: the next lesson, or a course that still needs coursework.
  RestFocus = Data.define(:kind, :course, :session)
  # The celebration after the last lesson of today: counts and the week's studied days.
  Reward = Data.define(:lessons, :minutes, :xp, :studied_on, :week)
  # Useful steps beyond the selected day's lessons: studying first, then course setup.
  Action = Data.define(:kind, :course, :session) do
    # Study rows and plan errors are never dismissible; only course setup is.
    def dismissible? = session.nil? && Dismissal::KINDS.include?(kind.to_s)
  end

  # A question from a recently completed lesson. Its answer stays in the lesson until
  # the student has revealed it there, so practice evidence remains trustworthy.
  def self.recall_for(user, today:, completed: nil)
    completed ||= user.study_sessions.where.not(completed_at: nil)
      .order(completed_at: :desc, id: :desc).limit(RECENT_LIMIT).to_a
    lesson = Lesson.ready.where(study_session: completed).includes(:current_revision, :exercise_reveals, :study_session)
      .sort_by { |item| item.study_session.completed_at }.reverse
      .find { |item| item.current_revision&.exercises.present? }
    return unless lesson

    exercises = lesson.current_revision.exercises
    index = today.jd % exercises.size
    exercise = exercises[index]
    revealed = lesson.exercise_reveals.any? { |reveal| reveal.exercise_digest == ExerciseReveal.digest(exercise) }
    Recall.new(lesson: lesson, index: index, question: exercise["question"], answer: (exercise["answer"] if revealed))
  end

  attr_reader :today, :date, :clock

  def initialize(user, date: nil, clock: StudyClock.new(user))
    @user = user
    @clock = clock
    @schedule = StudySchedule.new(user, clock: clock)
    @schedule.refresh!
    @today = clock.today
    @date = requested_date(date)
  end

  # Which layout Today gives the selected day. A running break wins; a student
  # without courses is welcomed; an exam on the day outranks the period's plan.
  def mode
    @mode ||=
      if break_period then :break
      elsif courses.empty? then :welcome
      elsif exam_day_exams.any? then :exam_day
      elsif exam_period then :exam_period
      else :semester
      end
  end

  # Today and the six days after it, the days a student can pick.
  def week = @week ||= (today..(today + 6)).to_a

  # This calendar week and the next. A day is :done when every lesson on it is completed and :planned when any remain.
  def fortnight
    @fortnight ||= begin
      days = today.beginning_of_week..(today.beginning_of_week + 13)
      statuses = user.study_sessions.where(scheduled_on: days).group(:scheduled_on)
        .pluck(:scheduled_on, Arel.sql("COUNT(*)"), Arel.sql("COUNT(completed_at)"))
        .to_h { |scheduled_on, total, completed| [ scheduled_on, total == completed ? :done : :planned ] }
      exams = Exam.where(course: user.courses, date: days).order(:date).index_by(&:date)
      days.map { |day| CalendarDay.new(date: day, status: statuses[day], exam: exams[day]) }
    end
  end

  def sessions
    @sessions ||= user.study_sessions.includes(learning_path: :course)
      .where(scheduled_on: date).chronological.to_a
  end

  def recommended_session
    return @recommended_session if defined?(@recommended_session)

    @recommended_session = sessions.find { |session| !session.completed? }
  end

  def minutes = @minutes ||= sessions.sum(&:minutes)

  def minutes_left = sessions.reject(&:completed?).sum(&:minutes)

  def minutes_done = minutes - minutes_left

  # Minutes of lessons finished since Monday, in the student's time zone.
  def week_minutes_done
    @week_minutes_done ||= user.study_sessions.where(completed_at: clock.start_of(today.beginning_of_week)..).sum(:minutes)
  end

  # XP is shown, never stored: each finished lesson is worth a fixed 60.
  XP_PER_LESSON = 60

  # The reward for finishing every lesson planned today; nil while any remain.
  def reward
    return unless sessions.any? && sessions.all?(&:completed?)

    week = today.beginning_of_week..(today.beginning_of_week + 6)
    Reward.new(
      lessons: sessions.size,
      minutes: sessions.sum(&:minutes),
      xp: sessions.size * XP_PER_LESSON,
      studied_on: user.study_sessions.where.not(completed_at: nil).where(scheduled_on: week).distinct.pluck(:scheduled_on),
      week: week.to_a
    )
  end

  def conflicts = @conflicts ||= schedule.conflicts.to_a

  def recall
    return @recall if defined?(@recall)

    @recall = self.class.recall_for(user, today: today, completed: recently_completed)
  end

  def next_actions = @next_actions ||= visible_next_actions.first(NEXT_ACTIONS_LIMIT)

  # Setup rows the student dismissed for now, so Today can offer to bring them back.
  def dismissed_next_actions
    @dismissed_next_actions ||= next_action_candidates.select { |action| dismissed_action?(action) }
  end

  # The next-class tile asks the first course still missing its times, until the student says not now.
  def class_times_prompt
    courses.find { |course| course.class_time.blank? && !dismissed_kind?(course, :add_class_times) }
  end

  def next_session
    return @next_session if defined?(@next_session)

    @next_session = user.study_sessions.includes(learning_path: :course)
      .unfinished.where(scheduled_on: (date + 1)..).chronological.first
  end

  def rest_focus
    return @rest_focus if defined?(@rest_focus)

    @rest_focus =
      if sessions.any? then nil
      elsif next_session then RestFocus.new(kind: :next_lesson, course: next_session.course, session: next_session)
      elsif (course = course_progress.find { |progress| progress.state == :needs_coursework }&.course)
        RestFocus.new(kind: :add_coursework, course: course, session: nil)
      end
  end

  def next_exam
    return @next_exam if defined?(@next_exam)

    @next_exam = future_exams.first
  end

  def courses = @courses ||= all_courses.first(4)

  # The next class across every course; days inside an exam period or its break have none.
  def next_class
    return @next_class if defined?(@next_class)

    @next_class = all_courses.filter_map do |course|
      starts_at = ClassMeetings.new(course, clock: clock).next_at
      [ course, starts_at ] if starts_at
    end.min_by(&:last)
  end

  # The current exam period only on the actual day, so Today switches layout
  # without changing the semester desk or other selected dates.
  def exam_period
    clock.exam_period if date == today && clock.exam_period?
  end

  # The break that follows the exam period. Today shows the wrap-up instead of
  # a plan on its days while the break is actually running.
  def break_period
    clock.exam_period if clock.break? && clock.phase(date) == :break
  end

  # The exams today, when today falls inside the active exam period. The hero
  # leads with these; Today shows no heavy plan for their courses.
  def exam_day_exams
    return @exam_day_exams if defined?(@exam_day_exams)

    @exam_day_exams = exam_period ? exam_period.exams_on(date) : []
  end

  # The day-after Nova check-ins: one per exam from yesterday that has not been
  # answered or dismissed. They stay available through the break that follows.
  def exam_check_ins
    return @exam_check_ins if defined?(@exam_check_ins)

    @exam_check_ins =
      if date == today && clock.exam_period
        clock.exam_period.check_in_exams(on: today)
      else
        []
      end
  end

  def preparing_courses = @preparing_courses ||= all_courses.select(&:path_preparing?)

  def materials_needing_attention
    @materials_needing_attention ||= user.materials.needs_attention.with_attached_file.includes(:course).limit(3).to_a
  end

  def preparing? = preparing_courses.any?

  private
    attr_reader :user, :schedule

    def next_action_candidates
      @next_action_candidates ||= [ *study_actions, *course_actions ].reject { |action| featured_action?(action) }
    end

    def visible_next_actions
      @visible_next_actions ||= next_action_candidates.reject { |action| dismissed_action?(action) }
    end

    # An empty day's card already offers this step.
    def featured_action?(action)
      focus = rest_focus or return false
      focus.session ? action.session == focus.session : action.kind == focus.kind && action.course == focus.course
    end

    def study_actions
      [ ahead_session, *practice_sessions ].compact.uniq.map do |session|
        Action.new(kind: session.purpose == "practice" ? :practice : :get_ahead, course: session.course, session: session)
      end
    end

    # Reviews are spaced on purpose, so only new material is offered early.
    def ahead_session
      return if unfinished_today?

      upcoming_sessions.find { |session| session.purpose == "learn" }
    end

    def course_actions
      # The Next exam card already offers the first course when no exam is set.
      exam_prompted = courses.first unless next_exam
      course_progress.flat_map do |progress|
        kinds = []
        kinds << :plan_error if progress.state == :error
        kinds << :add_coursework if progress.state == :needs_coursework
        kinds << :more_coursework if progress.state == :completed
        kinds << :add_exam unless progress.next_exam || progress.course == exam_prompted
        kinds << :add_class_times if progress.course.class_time.blank?
        kinds.map { |kind| Action.new(kind: kind, course: progress.course, session: nil) }
      end.sort_by.with_index { |action, index| [ ACTION_PRIORITY.index(action.kind), index ] }
    end

    def unfinished_today?
      return @unfinished_today if defined?(@unfinished_today)

      @unfinished_today =
        if date == today && defined?(@sessions)
          sessions.any? { |session| !session.completed? }
        else
          user.study_sessions.unfinished.where(scheduled_on: today).exists?
        end
    end

    def practice_sessions
      @practice_sessions ||= user.study_sessions.includes(learning_path: :course)
        .unfinished.where(purpose: "practice", scheduled_on: (today + 1)..).chronological.limit(2).to_a
    end

    def upcoming_sessions
      @upcoming_sessions ||= user.study_sessions.includes(learning_path: :course)
        .unfinished.where(scheduled_on: (today + 1)..).chronological.limit(3).to_a
    end

    def recently_completed
      @recently_completed ||= user.study_sessions.includes(learning_path: :course)
        .where.not(completed_at: nil).order(completed_at: :desc, id: :desc).limit(RECENT_LIMIT).to_a
    end

    # Each displayed course's Progress, counted in SQL for every course at once.
    def course_progress
      @course_progress ||= Progress.for_courses(courses, today: today).values
    end

    def dismissed_action?(action) = dismissed_kind?(action.course, action.kind)

    def dismissed_kind?(course, kind)
      active_dismissal_keys.include?([ course.id, kind.to_s ])
    end

    def active_dismissal_keys
      @active_dismissal_keys ||= Dismissal.active(today).where(user: user).pluck(:course_id, :kind)
    end

    def all_courses = @all_courses ||= user.courses.includes(:learning_path).reverse_chronologically.to_a

    def future_exams
      @future_exams ||= Exam.includes(:course).where(course: user.courses, date: today..).order(:date).to_a
    end

    def requested_date(value)
      Date.iso8601(value.to_s)
    rescue Date::Error
      today
    end
end
