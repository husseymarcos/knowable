class StudyDay
  NEXT_ACTIONS_LIMIT = 4
  ACTION_PRIORITY = %i[plan_error add_coursework more_coursework add_exam add_class_times].freeze
  private_constant :ACTION_PRIORITY

  # A day of the two calendar weeks around today: whether lessons are planned or all done, and any exam.
  CalendarDay = Data.define(:date, :status, :exam)
  # The celebration after the last lesson of today: counts and the week's studied days.
  Reward = Data.define(:lessons, :minutes, :xp, :studied_on, :week)
  # A useful step beyond the day's lessons, all of them course setup.
  Action = Data.define(:kind, :course) do
    # Plan errors stay until they are fixed; the rest can wait a week.
    def dismissible? = Dismissal::KINDS.include?(kind.to_s)
  end

  attr_reader :today, :clock

  def initialize(user, clock: StudyClock.new(user))
    @user = user
    @clock = clock
    @schedule = StudySchedule.new(user, clock: clock)
    @schedule.refresh!
    @today = clock.today
  end

  # Which layout Today shows. A running break wins; a student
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
    # When the path has already been rendered (e.g. :exam_period home, where
    # the path partial loads every session before _exam_period reads today's
    # count/minutes), reuse its loaded sessions: their path/course preloads
    # are the same narrow ones used below. sessions_for_day loads nothing
    # when the path is unloaded (e.g. :exam_day, whose list renders before
    # the path), so the query below stays the fallback. Checking the guard
    # only builds the StudyPath (refresh: false, see #path); it never loads
    # its sessions.
    @sessions ||= path.sessions_for_day(today) || begin
      loaded = user.study_sessions.where(scheduled_on: today).chronological.to_a
      # Narrow preloads, one level at a time: today's views read milestones
      # (via session.sources) and the course identity (id/name/emoji/color)
      # through the path, never its wide text columns.
      ActiveRecord::Associations::Preloader.new(records: loaded, associations: :learning_path, scope: LearningPath.select(:id, :course_id, :milestones)).call
      paths = loaded.map(&:learning_path).compact.uniq(&:id)
      ActiveRecord::Associations::Preloader.new(records: paths, associations: :course, scope: Course.select(:id, :name, :emoji, :color)).call
      loaded
    end
  end

  def minutes = @minutes ||= sessions.sum(&:minutes)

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

  # Lessons that fit no day. Paused courses wait on purpose, so theirs are not a problem to solve.
  def conflicts = path.unplaced

  def next_actions = @next_actions ||= visible_next_actions.first(NEXT_ACTIONS_LIMIT)

  # Setup rows the student dismissed for now, so Today can offer to bring them back.
  def dismissed_next_actions
    @dismissed_next_actions ||= next_action_candidates.select { |action| dismissed_action?(action) }
  end

  # Everything learned, planned and examined, as one scroll through time.
  def path = @path ||= StudyPath.new(user, clock: clock, refresh: false)

  # The course an empty path points to: its plan cannot start without files.
  def course_needing_coursework
    return @course_needing_coursework if defined?(@course_needing_coursework)

    @course_needing_coursework = (course_progress.find { |progress| progress.state == :needs_coursework }&.course if path.next_up.nil?)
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

  def exam_period
    clock.exam_period if clock.exam_period?
  end

  # The break that follows the exam period. Today shows the wrap-up instead of
  # a plan while it runs.
  def break_period
    clock.exam_period if clock.break?
  end

  # The exams today, when today falls inside the active exam period. The hero
  # leads with these; Today shows no heavy plan for their courses.
  def exam_day_exams
    return @exam_day_exams if defined?(@exam_day_exams)

    @exam_day_exams = exam_period ? exam_period.exams_on(today) : []
  end

  # The day-after Nova check-ins: one per exam from yesterday that has not been
  # answered or dismissed. They stay available through the break that follows.
  def exam_check_ins
    @exam_check_ins ||= clock.exam_period ? clock.exam_period.check_in_exams(on: today) : []
  end

  def preparing_courses = @preparing_courses ||= all_courses.select(&:path_preparing?)

  def materials_needing_attention
    @materials_needing_attention ||= user.materials.needs_attention.with_attached_file.includes(:course).limit(3).to_a
  end

  def preparing? = preparing_courses.any?

  # The signature the poller compares against what is already on screen: one
  # tiny pluck of the student's paths, never the StudyPath/session loads.
  def preparing_signature(now: Time.current)
    LearningPath.preparing_signature_for(user, now: now)
  end

  private
    attr_reader :user, :schedule

    def next_action_candidates
      # An empty path already asks for this course's files.
      @next_action_candidates ||= course_actions.reject { |action| action.kind == :add_coursework && action.course == course_needing_coursework }
    end

    def visible_next_actions
      @visible_next_actions ||= next_action_candidates.reject { |action| dismissed_action?(action) }
    end

    def course_actions
      course_progress.flat_map do |progress|
        kinds = []
        kinds << :plan_error if progress.state == :error
        kinds << :add_coursework if progress.state == :needs_coursework
        kinds << :more_coursework if progress.state == :completed
        kinds << :add_exam unless progress.next_exam
        kinds << :add_class_times if progress.course.class_time.blank?
        kinds.map { |kind| Action.new(kind: kind, course: progress.course) }
      end.sort_by.with_index { |action, index| [ ACTION_PRIORITY.index(action.kind), index ] }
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
end
