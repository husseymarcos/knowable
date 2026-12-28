# One student's exam period and the break that follows it. Each period is its
# own record so past exam periods stay as history. A course in
# +paused_course_ids+ has no final this term; its classes pause until the break
# ends. The planner reads the period, so its dates and courses are schedule inputs.
class ExamPeriod < ApplicationRecord
  include ScheduleInput
  BREAK_DAYS = { 0 => 0, 1 => 7, 2 => 14 }.freeze
  DAILY_MINUTES = [ 60, 120, 180, 240 ].freeze

  belongs_to :user

  validates :starts_on, :ends_on, :break_ends_on, presence: true
  validates :daily_minutes, inclusion: { in: DAILY_MINUTES }
  validate :ends_after_starts
  validate :break_starts_after_exams
  validate :one_active_or_upcoming_period
  validate :paused_courses_belong_to_user

  schedule_inputs %w[id user_id starts_on ends_on break_ends_on daily_minutes paused_course_ids final_exam_ids], owner: -> { user }

  scope :active_or_upcoming_on, ->(date) { where("break_ends_on > ?", date) }

  # The active or next period on a day. StudyClock#exam_period reads this for today.
  def self.current_for(user, on:)
    user.exam_periods.active_or_upcoming_on(on).order(:starts_on).last
  end

  def paused_course_ids=(value)
    super(Array(value).compact_blank.map { |id| Integer(id, exception: false) }.compact.uniq)
  end

  def final_exam_ids=(value)
    super(Array(value).compact_blank.map { |id| Integer(id, exception: false) }.compact.uniq)
  end

  # Every paused course, narrowly loaded for the Home tile's name and emoji.
  # Memoized on this request-scoped instance; the memo keys on
  # +paused_course_ids+, so a direct reassignment re-reads.
  def paused_courses
    load_paused_courses_memo unless paused_courses_memo_fresh?
    @paused_courses_memo[:list]
  end

  # Sets the period's dates, budget and each course's final in one save. A course
  # with a final date is unpaused; every other course pauses until the break ends.
  # The period and its finals change together, so the plan rebuilds once.
  def configure!(starts_on:, ends_on:, break_weeks:, daily_minutes:, finals: {})
    self.class.transaction do
      StudySchedule.batch do
        reload if persisted?
        start_date = parse_date(starts_on)
        end_date = parse_date(ends_on)
        weeks = break_weeks.presence&.to_i || 1

        assign_attributes(
          starts_on: start_date,
          ends_on: end_date,
          break_ends_on: end_date && end_date + BREAK_DAYS.fetch(weeks, BREAK_DAYS[1]),
          daily_minutes: daily_minutes
        )
        self.paused_course_ids = configured_paused_course_ids(finals)
        save!
        update!(final_exam_ids: sync_finals!(finals)) if finals.any?
      end
    end
    reset_exam_cache
  end

  # Starts the break on the given day instead of after the last final.
  def end_early!(on: today)
    break_length = break_ends_on - ends_on
    self.ends_on = [ on, starts_on ].max
    self.break_ends_on = ends_on + break_length
    save.tap { |saved| reset_exam_cache if saved }
  end

  # A retake keeps the course in the plan by replacing the answered final.
  def replace_final!(exam, with: nil)
    ids = (Array(final_exam_ids) - [ exam.id ])
    ids << with.id if with
    ids.uniq!
    return if ids == final_exam_ids

    update!(final_exam_ids: ids)
    reset_exam_cache
  end

  # A course with no final stays out of the plan until the break ends.
  def paused_course?(course, on: today)
    paused_course_ids.include?(course.id) && classes_paused_on?(on)
  end

  # The course's final still inside the active period, from the same plan the
  # rest of the exam surfaces read.
  def active_final_for(course, on: today)
    return unless during_exam_period?(on)

    exams_in_period
      .select { |exam| exam.course_id == course.id && exam.date >= on }
      .min_by { |exam| [ exam.date, exam.id ] }
  end

  # The shared pace calculation, only while both today and the exam sit inside
  # the exam period.
  def pace_for(exam, on: today, sessions: nil)
    return unless during_exam_period?(on) && exam && during_exam_period?(exam.date)

    exam.pace(on, starts_on, sessions: sessions)
  end

  # The next final that covers the session, for Today's lesson reason.
  def next_exam_for(session, on: today)
    exams.select { |exam| exam.course_id == session.course.id && exam.date >= on && exam.covers?(session) }.min_by(&:date)
  end

  def exams_on(date)
    exams.select { |exam| exam.date == date }
  end

  # The exams that opened the day-after check-in.
  def check_in_exams(on: today)
    exams.select { |exam| exam.date == on - 1 && exam.outcome.nil? && !exam.check_in_dismissed? }
  end

  # The final the setup modal starts from: the stored one, else the course's
  # latest exam with the plan's canonical tie-breaker.
  def setup_exam_for(course)
    stored = if course.exams.loaded?
      ids = Array(final_exam_ids)
      course.exams.select { |exam| ids.include?(exam.id) }.min_by { |exam| [ exam.date, exam.id ] }
    else
      stored_final_for(course.id)
    end
    stored || course.exams.max_by { |exam| [ exam.date, exam.id ] }
  end

  # Every final setup stored, including paused courses, so a course can be
  # re-enabled without falling back to another exam. Memoized on this
  # request-scoped instance so every course lookup shares one join/preload;
  # the memo keys on +final_exam_ids+, so a direct reassignment re-reads.
  def final_exams
    load_final_exams_memo unless final_exams_memo_fresh?
    @final_exams_memo[:list]
  end

  # The finals Today shows, one per unpaused course. A stored final wins; a
  # course without one falls back to its latest unanswered exam, then the
  # latest-created on a tie. Paused courses keep their old exam record but are
  # left out here. An answered final leaves the plan; a retake replaces it.
  def exams
    @exams ||= begin
      courses = user.courses.includes(:exams)
      courses = courses.where.not(id: paused_course_ids) if paused_course_ids.any?
      courses = courses.to_a
      # Derive stored finals from this preload locally; the paused exclusion
      # above must not narrow the +final_exams+ memo, which keeps paused finals.
      ids = Array(final_exam_ids)
      stored = courses.flat_map { |course| course.exams.select { |exam| ids.include?(exam.id) } }
        .sort_by { |exam| [ exam.date, exam.id ] }
      courses.filter_map do |course|
        candidates = course.exams.select { |exam| exam.outcome.nil? }
        stored.find { |exam| exam.course_id == course.id && exam.outcome.nil? } || candidates.max_by { |exam| [ exam.date, exam.id ] }
      end.sort_by(&:date)
    end
  end

  # Finals that fall on a day of the exam period itself, for the shared dots
  # and Today's two-week calendar.
  def exams_in_period
    exams.select { |exam| during_exam_period?(exam.date) }
  end

  # Minutes completed inside the period, read in the student's time zone.
  def studied_minutes = break_stats.first

  # The break's last day, the one Today names. +break_ends_on+ is the day the
  # semester resumes, so it is exclusive.
  def break_last_day = break_ends_on - 1

  # "New semester?" appears in the last two days of the break only.
  def new_semester_prompt?(on = today)
    during_break?(on) && on >= break_ends_on - 2
  end

  # The wrap-up lists the finals the student sat plus the unchecked finals the
  # period still had, one per unpaused course. Answered exams leave Today's plan,
  # so they come from the period's date range; retakes stay with their original.
  def wrap_up_exams
    @wrap_up_exams ||= begin
      answered = Exam.includes(:course, :retakes).joins(:course)
        .where(courses: { user_id: user_id })
        .where.not(outcome: nil)
        .where(retake_of_id: nil)
        .where(date: starts_on...break_ends_on)
      answered_course_ids = answered.map(&:course_id)
      unchecked = exams.reject(&:retake?).select do |exam|
        during_exam_period?(exam.date) &&
          (final_exam_ids.include?(exam.id) || !answered_course_ids.include?(exam.course_id))
      end
      ActiveRecord::Associations::Preloader.new(records: unchecked, associations: :retakes).call if unchecked.any?
      (answered.to_a + unchecked).uniq(&:id).sort_by { |exam| [ exam.date, exam.id ] }
    end
  end

  def exams_taken = wrap_up_exams.size

  # Completed study sessions inside the exam period, read in the student's time
  # zone. +ends_on+ is the day after the last exam, so the break is excluded.
  def completed_sessions
    user.study_sessions.where(completed_at: starts_on.in_time_zone(user.study_timezone)...ends_on.in_time_zone(user.study_timezone))
  end

  # A topic is one learning path position, even when its lesson, practice and
  # reviews were all completed.
  def topics_covered = break_stats.second

  # One pluck behind both break stats: completed_sessions is the exact shared
  # scope, and minutes/position are NOT NULL, so the Ruby sum/uniq pairs match
  # the SQL SUM/DISTINCT they replace.
  def break_stats
    @break_stats ||= begin
      rows = completed_sessions.pluck(:minutes, :learning_path_id, :position)
      [ rows.sum { |minutes, _path_id, _position| minutes || 0 }, rows.map { |_minutes, path_id, position| [ path_id, position ] }.uniq.size ]
    end
  end

  def day_number(on = today)
    (on - starts_on).to_i + 1
  end

  def during_exam_period?(date)
    date >= starts_on && date < ends_on
  end

  def during_break?(date)
    date >= ends_on && date < break_ends_on
  end

  def classes_paused_on?(date)
    during_exam_period?(date) || during_break?(date)
  end

  def today = StudyClock.new(user).today

  private
    def reset_exam_cache
      @exams = nil
      @wrap_up_exams = nil
      @final_exams_memo = nil
      @paused_courses_memo = nil
    end

    def final_exams_memo_fresh?
      !@final_exams_memo.nil? && @final_exams_memo[:ids] == Array(final_exam_ids)
    end

    def load_final_exams_memo
      stored = if Array(final_exam_ids).empty?
        []
      else
        Exam.includes(:course).joins(:course)
          .where(courses: { user_id: user_id }, id: final_exam_ids)
          .order(:date, :id).to_a
      end
      by_course = {}
      stored.each { |exam| by_course[exam.course_id] ||= exam }
      @final_exams_memo = { ids: Array(final_exam_ids).dup, list: stored, by_course: by_course }
    end

    def paused_courses_memo_fresh?
      !@paused_courses_memo.nil? && @paused_courses_memo[:ids] == Array(paused_course_ids)
    end

    def load_paused_courses_memo
      list = if Array(paused_course_ids).empty?
        []
      else
        user.courses.where(id: paused_course_ids).select(:id, :name, :emoji).to_a
      end
      @paused_courses_memo = { ids: Array(paused_course_ids).dup, list: list }
    end

    def stored_final_for(course_id)
      final_exams
      @final_exams_memo[:by_course][course_id]
    end

    def configured_paused_course_ids(finals)
      return Array(paused_course_ids) if finals.empty?

      paused = user.courses.pluck(:id)
      finals.each do |course_id, row|
        paused.delete(course_id) if row[:has_final] && parse_date(row[:date])
      end
      paused
    end

    # Returns the stored final id for each course, updating the chosen record
    # when a midterm shares its date.
    def sync_finals!(finals)
      ids = Array(final_exam_ids).dup
      finals.each do |course_id, row|
        date = parse_date(row[:date])
        next unless row[:has_final] && date

        course = user.courses.find_by(id: course_id)
        next unless course

        stored = stored_final_for(course.id)
        exam = stored || course.exams.order(:date, :id).last
        if exam
          exam.update!(date: date)
        else
          exam = course.exams.create!(title: final_title(course), date: date)
        end
        @final_exams_memo = nil
        ids << exam.id
      end
      ids.uniq
    end

    def final_title(course)
      I18n.t("study.exam_period.default_final_title", course: course.name).first(100)
    end

    def parse_date(value)
      return value if value.is_a?(Date)

      Date.iso8601(value.to_s)
    rescue Date::Error, ArgumentError
      nil
    end

    def ends_after_starts
      return if starts_on.blank? || ends_on.blank?
      errors.add(:ends_on, "must be after the start date") unless ends_on > starts_on
    end

    def break_starts_after_exams
      return if ends_on.blank? || break_ends_on.blank?
      errors.add(:break_ends_on, "must not end before the exam period") unless break_ends_on >= ends_on
    end

    def one_active_or_upcoming_period
      return if user.blank? || break_ends_on.blank? || break_ends_on <= today

      conflict = user.exam_periods.where.not(id: id).active_or_upcoming_on(today).exists?
      errors.add(:base, "You already have an exam period or break scheduled.") if conflict
    end

    def paused_courses_belong_to_user
      return if user.blank? || paused_course_ids.blank?

      found = user.courses.where(id: paused_course_ids).count
      errors.add(:paused_course_ids, "must refer to your courses") unless found == paused_course_ids.size
    end
end
