# One scroll through a student's time: lessons already learned, today, then the days and exams ahead.
# Today shows every course; a course page shows the same path for that course alone.
class StudyPath
  Day = Data.define(:date, :sessions, :exams)

  attr_reader :today

  def initialize(user, clock: StudyClock.new(user), course: nil, refresh: true, sessions: nil, exams: nil)
    @user = user
    @clock = clock
    @course = course
    @today = clock.today
    @injected_sessions = sessions
    # Only a course path may reuse already-loaded exams; the home and lesson
    # paths (no course) keep querying for every course's exams.
    @injected_exams = course ? exams : nil
    @schedule_refreshed = false
    # A lesson missed yesterday moves forward before anything is shown.
    if refresh
      refreshed_on = user.schedule_refreshed_on
      StudySchedule.new(user, clock: clock).refresh!
      # Injected sessions were loaded before this refresh; a rebuild in it
      # rescheduled them, so they must be reloaded before display (see #sessions).
      @schedule_refreshed = user.schedule_refreshed_on != refreshed_on
    end
  end

  # Finished before today, oldest first, so the latest one sits right above today.
  def finished = @finished ||= sessions.select { |session| session.completed? && finished_on(session) < today }.sort_by(&:completed_at)

  # What is planned for today, plus anything finished today ahead of its date.
  def current
    @current ||= sessions.select { |session| session.completed? ? finished_on(session) == today : session.scheduled_on == today }
      .sort_by { |session| [ session.completed? ? 0 : 1, session.completed_at.to_i, *session.plan_position ] }
  end

  # The one lesson to start now.
  def next_session = current.find { |session| !session.completed? }

  # The lesson after everything already done, today or later.
  def next_up = next_session || days.flat_map(&:sessions).first || unplaced.first

  def done_for_today? = current.any? && next_session.nil?

  # Every later day that holds lessons or an exam.
  def days
    @days ||= begin
      planned = sessions.select { |session| !session.completed? && session.scheduled_on&.after?(today) }
        .sort_by(&:plan_position).group_by(&:scheduled_on)
      later_exams = exams.select { |exam| exam.date > today }.group_by(&:date)
      (planned.keys | later_exams.keys).sort.map do |date|
        Day.new(date: date, sessions: planned.fetch(date, []), exams: later_exams.fetch(date, []))
      end
    end
  end

  def exams_today = exams.select { |exam| exam.date == today }

  # Lessons the plan could not place before their exam or inside the study time available.
  # A course paused for the exam period is waiting on purpose, so its lessons stay out.
  def unplaced
    @unplaced ||= sessions.select { |session| !session.completed? && session.scheduled_on.nil? && !clock.course_paused?(session.course) }.sort_by(&:plan_position)
  end

  # The already-loaded sessions belonging to one learning path, for callers
  # that need that path's sessions (e.g. a lesson's neighbours) without
  # loading them a second time.
  def sessions_for_path(learning_path_id)
    sessions.select { |session| session.learning_path_id == learning_path_id }
  end

  # The already-loaded sessions scheduled for one day, in the same
  # chronological (scheduled_on, position, id) order as StudySession.chronological,
  # for callers that need one day's sessions (e.g. StudyDay) without loading
  # them a second time. Returns nil — and loads nothing — until the path's
  # sessions have been loaded, so callers can fall back to their own query.
  # select/sort_by build a new array, leaving @sessions unmutated for the
  # other readers (e.g. inject_exam_sessions).
  def sessions_for_day(day)
    return unless sessions_loaded?

    @sessions.select { |session| session.scheduled_on == day }.sort_by(&:plan_position)
  end

  def sessions_loaded? = instance_variable_defined?(:@sessions)

  # Hands each exam its course's already-loaded sessions so the home exam
  # tiles' pace/topics run no per-exam query. Does nothing (and loads
  # nothing) until the path's sessions have been loaded, e.g. by rendering
  # the path; returns whether the exams were injected.
  def inject_exam_sessions(exams)
    return false unless sessions_loaded?

    by_course = @sessions.group_by { |session| session.course.id }
    exams.each { |exam| exam.sessions = by_course.fetch(exam.course_id, []) }
    true
  end

  # A finished lesson whose latest answer to some problem still missed the idea.
  def needs_another_look?(session) = shaky_session_ids.include?(session.id)

  private
    attr_reader :user, :clock, :course

    def sessions
      @sessions ||= begin
        loaded = loaded_sessions
        # Narrow preloads, one level at a time: a single Preloader scope would
        # merge into every branch. Only milestones (via session.sources) and
        # the course identity are read from the path, and id/name/emoji/color
        # from its course. Records whose path is already loaded are skipped,
        # so injected sessions carrying their path cost no extra query.
        ActiveRecord::Associations::Preloader.new(records: loaded, associations: :learning_path, scope: LearningPath.select(:id, :course_id, :milestones)).call
        paths = loaded.map(&:learning_path).compact.uniq(&:id)
        ActiveRecord::Associations::Preloader.new(records: paths, associations: :course, scope: Course.select(:id, :name, :emoji, :color)).call
        loaded
      end
    end

    def loaded_sessions
      if @injected_sessions
        # The refresh above rebuilt the schedule after these were loaded, so
        # reload them by id in one query to show the new dates. Steady-state
        # requests keep the injected records and pay no session query.
        return @injected_sessions unless @schedule_refreshed

        ids = @injected_sessions.map(&:id)
        ids.empty? ? [] : StudySession.where(id: ids).includes(:lesson_card).to_a
      else
        scope = user.study_sessions.includes(:lesson_card)
        scope = scope.joins(:learning_path).where(learning_paths: { course_id: course.id }) if course
        scope.to_a
      end
    end

    def exams
      @exams ||= if @injected_exams
        # Install the full course (never a narrow select: Exam#valid_positions
        # reads course.learning_path on save) so reading exam.course needs no
        # query. select builds a new array, leaving the caller's unmutated.
        @injected_exams.each { |exam| exam.association(:course).target = course }
        @injected_exams.select { |exam| exam.date >= today }
      else
        Exam.includes(:course).where(course: course || user.courses, date: today..).order(:date, :id).to_a
      end
    end

    def finished_on(session) = clock.date_of(session.completed_at)

    def shaky_session_ids
      @shaky_session_ids ||= begin
        finished_ids = finished.map(&:id)
        if finished_ids.empty?
          Set.new
        else
          # Latest ready answer per exercise, ranked in SQL so only shaky session ids come back.
          ranked = Attempt.ready.joins(:lesson).where(lessons: { study_session_id: finished_ids }).select(
            "lessons.study_session_id AS study_session_id",
            "attempts.outcome AS outcome",
            "ROW_NUMBER() OVER (PARTITION BY lessons.study_session_id, attempts.exercise_index ORDER BY attempts.id DESC) AS latest_rank"
          )
          Attempt.from(ranked, :attempts).where(latest_rank: 1, outcome: "needs_practice").distinct.pluck(:study_session_id).to_set
        end
      end
    end
end
