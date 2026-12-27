class StudySchedule
  REVIEW_INTERVALS = [ 3, 7, 14 ].freeze
  REVIEW_MINUTES = 10
  PRACTICE_MINUTES = 15
  STALE_KEY = :study_schedule_stale_users
  private_constant :STALE_KEY

  # Marks a student's plan stale after a planner input changed (see ScheduleInput).
  # Outside a batch it rebuilds now; inside one the rebuild waits for the batch.
  def self.invalidate(user)
    if (stale = stale_users)
      stale[user.id] ||= user
    else
      new(user).rebuild!
    end
  end

  # Runs an operation that changes several planner inputs and rebuilds each
  # touched student's plan once when it ends. The outermost batch owns a
  # transaction (a savepoint inside another one) through the rebuild, so the
  # changes and the new plan commit together; when the block raises, both roll
  # back. Nested batches join the outermost one.
  def self.batch
    return yield if stale_users

    begin
      self.stale_users = {}
      ApplicationRecord.transaction(requires_new: true) do
        result = yield
        stale = stale_users
        self.stale_users = nil
        stale.each_value { |user| new(user).rebuild! }
        result
      end
    ensure
      self.stale_users = nil
    end
  end

  def self.stale_users = ActiveSupport::IsolatedExecutionState[STALE_KEY]

  def self.stale_users=(value)
    ActiveSupport::IsolatedExecutionState[STALE_KEY] = value
  end
  private_class_method :stale_users, :stale_users=

  attr_reader :user, :clock

  def initialize(user, clock: StudyClock.new(user))
    @user = user
    @clock = clock
  end

  def record_outcome!(session, outcome:)
    case outcome
    when "correct" then schedule_review(session)
    when "needs_practice" then schedule_practice(session)
    end
  end

  def rebuild!
    ActiveSupport::Notifications.instrument("rebuild.study_schedule", user_id: user.id) do
      user.with_lock do
        DateWriter.new(planner.assignments).save!
        user.update_columns(schedule_refreshed_on: today)
      end
    end
  end

  def refresh!
    return unless refresh_needed?

    user.with_lock do
      rebuild! if refresh_needed?
    end
    prepare_upcoming_lessons
  end

  def conflicts
    user.study_sessions.unfinished.where(scheduled_on: nil).includes(learning_path: :course)
  end

  def deadline_for(session, on: today)
    session.course.exams.select { |exam| exam.date >= on && (exam.covers?(session) || (session.purpose != "review" && (exam.positions.empty? || exam.positions.any? { |position| position > session.position }))) }.map(&:date).min
  end

  private
    def today = clock.today

    # A refreshed calendar is the moment a new study day's lessons become reachable.
    def prepare_upcoming_lessons
      paths_needing_preparation.find_each do |path|
        PrepareLessonsJob.perform_later(path)
      end
    end

    # Ready paths of this student with an unfinished, lesson-less session due
    # within the prefetch window — the lessons_to_prepare_through scope as one
    # EXISTS subquery, so a refresh costs one query instead of one per course.
    def paths_needing_preparation
      through = today + PrepareLessonsJob::PREFETCH_DAYS
      missing = StudySession.select(1)
        .where("study_sessions.learning_path_id = learning_paths.id")
        .unfinished.where.missing(:lesson).where(scheduled_on: ..through)
      LearningPath.joins(:course).where(courses: { user_id: user.id }, status: :ready)
        .where("EXISTS (?)", missing)
    end

    def planner = Planner.new(self, schedulable_sessions)

    # The planner reserves today's minutes from completions on or after local
    # midnight and places every unfinished session; earlier completions never
    # affect the plan, so a rebuild does not load the student's whole history.
    def schedulable_sessions
      loaded = user.study_sessions.unfinished
        .or(user.study_sessions.where(completed_at: clock.start_of(today)..))
        .order(:learning_path_id, :position, :id).to_a
      # Narrow preloads, one level at a time: the planner reads only
      # priority_position/course_id from the path, class_days/class_time from
      # its course (via ClassMeetings), and date/positions from its exams
      # (via deadline_for and the exam-day check).
      ActiveRecord::Associations::Preloader.new(records: loaded, associations: :learning_path, scope: LearningPath.select(:id, :course_id, :priority_position)).call
      paths = loaded.map(&:learning_path).compact.uniq(&:id)
      ActiveRecord::Associations::Preloader.new(records: paths, associations: :course, scope: Course.select(:id, :class_days, :class_time)).call
      courses = paths.map(&:course).compact.uniq(&:id)
      ActiveRecord::Associations::Preloader.new(records: courses, associations: :exams, scope: Exam.select(:id, :course_id, :date, :positions)).call
      loaded
    end

    def schedule_review(session)
      path = session.learning_path
      reviews = path.study_sessions.where(position: session.position, purpose: "review").count
      return if reviews >= REVIEW_INTERVALS.size

      deadline = deadline_for(session)
      not_before = [ today + REVIEW_INTERVALS.fetch(reviews), (deadline - 1 if deadline) ].compact.min
      path.study_sessions.find_or_create_by!(position: session.position, purpose: "review", not_before: not_before) do |review|
        review.topic = session.topic
        review.minutes = [ session.minutes, REVIEW_MINUTES ].min
      end
    end

    def schedule_practice(session)
      path = session.learning_path
      path.study_sessions.find_or_create_by!(position: session.position, purpose: "practice", completed_at: nil) do |practice|
        practice.topic = session.topic
        practice.minutes = [ session.minutes, PRACTICE_MINUTES ].min
      end
    end

    def refresh_needed?
      user.schedule_refreshed_on != today
    end
end
