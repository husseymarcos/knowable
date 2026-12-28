class Exam < ApplicationRecord
  include ScheduleInput
  # The day-after check-in answer, shown again in the break wrap-up.
  OUTCOMES = %w[good okay rough].freeze

  class InvalidCheckIn < StandardError; end
  class RetakeDateRequired < StandardError; end

  belongs_to :course
  belongs_to :retake_of, class_name: "Exam", optional: true, inverse_of: :retakes
  has_many :retakes, class_name: "Exam", foreign_key: :retake_of_id, inverse_of: :retake_of, dependent: :nullify
  validates :title, presence: true, length: { maximum: 100 }
  validates :date, presence: true
  validates :topics, length: { maximum: 2000 }
  validates :outcome, inclusion: { in: OUTCOMES }, allow_nil: true
  validate :valid_positions
  schedule_inputs %w[id date positions course_id], owner: -> { course.user }

  def retake? = retake_of_id.present?

  def retake_date = retakes.min_by(&:date)&.date

  # The result to show in the break wrap-up: a checked-in retake wins over the
  # original attempt when its rows are loaded.
  def wrap_up_outcome
    return outcome unless association(:retakes).loaded?

    retakes.select(&:outcome).max_by(&:date)&.outcome || outcome
  end

  def covers?(session)
    positions.empty? || positions.include?(session.position)
  end

  def check_in_dismissed? = check_in_dismissed_at.present?

  # Saves the day-after answer and, for a rough result with a retake, replaces
  # this final in the active period with a new exam. Returns the retake, if any.
  def record_check_in!(outcome:, retake: false, retake_on: nil)
    outcome = outcome.to_s
    raise InvalidCheckIn unless OUTCOMES.include?(outcome)

    clock = StudyClock.new(course.user)
    retake_date = check_in_retake_date(outcome, retake, retake_on, clock.today)

    self.class.transaction do
      StudySchedule.batch do
        update!(outcome: outcome)
        retake_exam = create_retake!(retake_date) if retake_date
        clock.exam_period&.replace_final!(self, with: retake_exam)
        retake_exam
      end
    end
  end

  # The plan's sessions this exam assesses, in plan order. Memoized per
  # instance (keyed on positions, like the finals memo) because readiness
  # and the home tile ask for the same exam's topics several times a render;
  # only position/schedule/completion are read, so only those are selected.
  # Callers that already hold the course's sessions (the course page, the
  # home path) pass them to topics_total/topics_done/readiness/pace as
  # +sessions:+ instead of querying per exam; the loaded set is filtered
  # by covers? and put in plan order exactly as the query below does.
  def sessions
    return @sessions if defined?(@sessions) && @sessions_positions == positions

    @sessions_positions = positions.dup
    found = StudySession.joins(:learning_path)
      .where(learning_paths: { course_id: course.id })
      .select(:id, :position, :scheduled_on, :completed_at, "learning_paths.id AS learning_path_id")
      .to_a
      .select { |session| covers?(session) }
    @sessions = found.sort_by(&:plan_position)
  end

  def topics_total(sessions: nil) = resolved(sessions).size

  def topics_done(sessions: nil) = resolved(sessions).count(&:completed?)

  # Readiness is the share of the exam's topics already learned, as a percentage.
  def readiness(sessions: nil)
    total = topics_total(sessions: sessions)
    total.zero? ? 0 : (topics_done(sessions: sessions) * 100.0 / total).round
  end

  # Where an even pace from the period start to the exam date would put the
  # student today, as a percentage. Today and the course page share this.
  def expected(today, starts_on)
    span = (date - starts_on).to_i
    return 100 if span <= 0

    ((today - starts_on) * 100.0 / span).round.clamp(0, 100)
  end

  # More than ten points ahead is Ahead, more than ten behind is Behind, and
  # everything between is On pace.
  def pace(today, starts_on, sessions: nil)
    gap = readiness(sessions: sessions) - expected(today, starts_on)
    gap > 10 ? :ahead : gap < -10 ? :behind : :on_pace
  end

  private
    def resolved(loaded)
      return sessions unless loaded

      loaded.select { |session| covers?(session) }.sort_by(&:plan_position)
    end
    def check_in_retake_date(outcome, retake, retake_on, on)
      return unless outcome == "rough" && retake

      date = parse_date(retake_on)
      raise RetakeDateRequired if date.nil? || date < on
      date
    end

    def create_retake!(date)
      course.exams.create!(
        title: I18n.t("study.exam_period.retake_title", course: course.name).first(100),
        date: date,
        retake_of: self
      )
    end

    def parse_date(value)
      return value if value.is_a?(Date)

      Date.iso8601(value.to_s)
    rescue Date::Error, ArgumentError
      nil
    end

    def valid_positions
      allowed = course.learning_path&.milestones&.each_index&.to_a || []
      errors.add(:positions, "must refer to topics in this course") unless positions.is_a?(Array) && (positions - allowed).empty?
    end
end
