class Lesson::Practice
  class NotReady < StandardError; end
  class InvalidExercise < StandardError; end
  class InvalidFollowUp < StandardError; end

  Task = Data.define(:index, :exercise, :attempts, :revealed, :active) do
    def latest = attempts.last
    def follow_up? = latest&.follow_up?
    def history = attempts[0...-1].reverse
    def solved? = latest&.ready? && latest.outcome == "correct"

    # The section this problem checks, counted from zero; nil for the set at the end.
    def section = Integer(exercise["part"], exception: false)&.then { |part| part - 1 if part.positive? }

    # Two misses in a row is when Nova steps in with the idea behind the problem.
    def stuck? = attempts.last(2).count { |attempt| attempt.ready? && attempt.outcome == "needs_practice" } == 2
  end

  def initialize(lesson)
    @lesson = lesson
  end

  def submit(attributes)
    @revealed_digests = nil
    @lesson.with_lock do
      raise NotReady unless @lesson.ready?

      attempt = @lesson.attempts.find_or_initialize_by(submission_token: attributes[:submission_token])
      return attempt if attempt.persisted?

      previous = @lesson.attempts.find(attributes[:previous_attempt_id]) if attributes[:previous_attempt_id].present?
      attempt.assign_attributes(attributes)
      attempt.previous_attempt = previous
      attempt.lesson_revision = @lesson.current_revision
      attempt.revealed = previous&.revealed? || revealed?(attempt.exercise)
      unless attempt.save
        raise InvalidFollowUp if attempt.errors[:previous_attempt].any?
      end
      attempt
    end
  ensure
    @attempts = nil
    # Failed submissions must not leave invalid unsaved Attempts on the Lesson.
    @lesson.association(:attempts).reset
  end

  def reveal!(exercise_index)
    @lesson.with_lock do
      raise NotReady unless @lesson.ready?

      index = Integer(exercise_index, exception: false)
      raise InvalidExercise unless index && index >= 0 && @lesson.current_revision.exercises[index]

      @lesson.exercise_reveals.find_or_create_by!(exercise_digest: ExerciseReveal.digest(@lesson.current_revision.exercises[index]))
      @revealed_digests = nil
      index
    end
  end

  def tasks(active_index: nil)
    current = attempts.select { |attempt| attempt.lesson_revision_id == @lesson.current_revision_id }
    requested = Integer(active_index, exception: false)
    exercises = @lesson.current_revision.exercises
    active = requested&.between?(0, exercises.size - 1) ? requested : (current.last&.exercise_index || 0)
    grouped = current.group_by(&:exercise_index)
    exercises.each_with_index.map do |exercise, index|
      Task.new(index: index, exercise: exercise, attempts: grouped.fetch(index, []),
        revealed: revealed?(exercise), active: index == active)
    end
  end

  def earlier_attempts
    attempts.reject { |attempt| attempt.lesson_revision_id == @lesson.current_revision_id }
  end

  def in_flight? = attempts.any?(&:in_flight?)

  # Digest of everything the practice section can show changing while an
  # attempt is generating: each attempt row's status, updated_at, exercise,
  # follow-up link and outcome, the lesson's current revision (tasks filter
  # attempts by it), and the revealed exercise digests. Rows are
  # [id, status, updated_at, exercise_index, previous_attempt_id, outcome]
  # sextuples, so the signature endpoint can feed it straight from one pluck
  # while the view feeds it the already-loaded attempts.
  def self.signature_for(rows, current_revision_id:, reveal_digests:)
    entries = rows.sort_by { |id, _status, _updated_at, _exercise_index, _previous_attempt_id, _outcome| id.to_i }.map do |id, status, updated_at, exercise_index, previous_attempt_id, outcome|
      "#{id}:#{status}:#{updated_at&.iso8601(6)}:#{exercise_index}:#{previous_attempt_id}:#{outcome}"
    end

    Digest::SHA256.hexdigest(([ current_revision_id.to_s ] + reveal_digests.map(&:to_s).sort + entries).join("|"))
  end
  private_class_method :signature_for

  # The lesson frame's polling digest from one UNION of the lesson's
  # attempt rows and revealed digests plus its current revision (whose
  # presence doubles as the user-scoped existence check). Raw updated_at
  # comes back as a String, so it is cast through the attribute type to
  # match the loaded record's iso8601(6) rendering byte for byte.
  # Returns nil when the lesson is not the user's.
  def self.signature_for_lesson(lesson_id:, user_id:)
    query = Attempt.sanitize_sql_array([ <<~SQL.squish, lesson_id, lesson_id, lesson_id, user_id ])
      SELECT id, status, updated_at, exercise_index, previous_attempt_id, outcome, NULL AS exercise_digest, 0 AS kind
      FROM "attempts" WHERE lesson_id = ?
      UNION ALL
      SELECT NULL, NULL, NULL, NULL, NULL, NULL, exercise_digest, 1
      FROM "exercise_reveals" WHERE lesson_id = ?
      UNION ALL
      SELECT NULL, NULL, NULL, NULL, NULL, NULL, CAST("lessons"."current_revision_id" AS TEXT), 2
      FROM "lessons"
      JOIN "study_sessions" ON "study_sessions"."id" = "lessons"."study_session_id"
      JOIN "learning_paths" ON "learning_paths"."id" = "study_sessions"."learning_path_id"
      JOIN "courses" ON "courses"."id" = "learning_paths"."course_id"
      WHERE "lessons"."id" = ? AND "courses"."user_id" = ?
    SQL
    updated_at_type = Attempt.type_for_attribute(:updated_at)
    rows = []
    reveal_digests = []
    found = false
    current_revision_id = nil
    Attempt.connection.select_rows(query).each do |id, status, updated_at, exercise_index, previous_attempt_id, outcome, exercise_digest, kind|
      if kind.to_i == 1
        reveal_digests << exercise_digest
      elsif kind.to_i == 2
        found = true
        current_revision_id = exercise_digest
      else
        rows << [ id, status, updated_at && updated_at_type.cast(updated_at), exercise_index, previous_attempt_id, outcome ]
      end
    end
    return unless found

    signature_for(rows, current_revision_id: current_revision_id, reveal_digests: reveal_digests)
  end

  def signature
    self.class.send(:signature_for,
      attempts.map { |attempt| [ attempt.id, attempt.status, attempt.updated_at, attempt.exercise_index, attempt.previous_attempt_id, attempt.outcome ] },
      current_revision_id: @lesson.current_revision_id,
      reveal_digests: revealed_digests
    )
  end

  private
    def attempts
      @attempts ||= @lesson.attempts.includes(:previous_attempt).order(:id).to_a
    end

    def revealed_digests
      @revealed_digests ||= @lesson.exercise_reveals.pluck(:exercise_digest)
    end

    def revealed?(exercise)
      revealed_digests.include?(ExerciseReveal.digest(exercise))
    end
end
