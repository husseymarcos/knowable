class Attempt < ApplicationRecord
  include Generatable
  self.generation_queue = :interactive
  belongs_to :lesson
  belongs_to :previous_attempt, class_name: "Attempt", optional: true
  has_many :follow_up_attempts, class_name: "Attempt", foreign_key: :previous_attempt_id, dependent: :nullify
  belongs_to :lesson_revision
  has_one :learning_record, dependent: :destroy
  enum :status, { pending: "pending", generating: "generating", ready: "ready", error: "error" }, validate: true
  validates :response_text, presence: true, length: { maximum: 4000 }
  validates :submission_token, presence: true, uniqueness: true, length: { maximum: 100 }
  validates :exercise_index, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validate :exercise_exists

  def exercise = previous_attempt ? previous_attempt.follow_up : lesson_revision.exercises[exercise_index]

  def follow_up? = ready? && outcome == "needs_practice" && follow_up["question"].present? && follow_up["answer"].present?

  def generate!
    return if ready?

    run!(:generating) do
      preloaded = self.class.eager_load(:lesson_revision, :previous_attempt, lesson: { study_session: { learning_path: { course: :user } } }).find(id)
      association(:lesson_revision).target = preloaded.lesson_revision
      association(:previous_attempt).target = preloaded.previous_attempt
      association(:lesson).target = preloaded.lesson
      result = Ai::Teaching.feedback(attempt: self)
      publish! { publish_feedback(result) }
    end
  end

  private
    def publish_feedback(result)
      outcome = result.fetch("outcome")
      update!(
        outcome: outcome,
        follow_up: outcome == "needs_practice" ? follow_up_from(result) : {},
        feedback: result.fetch("feedback").to_s.first(12_000)
      )
      record_learning_evidence(outcome, result["insight"])
    end

    def follow_up_from(result)
      task = result["follow_up"]
      return {} if task.blank?

      { "question" => task["question"].first(2_000), "answer" => task["answer"].first(4_000) }
    end

    def record_learning_evidence(outcome, insight)
      return if revealed || insight.blank?

      create_learning_record!(
        course: lesson.course,
        kind: outcome == "correct" ? "demonstrated" : "needs_practice",
        insight: insight.to_s.first(2_000)
      )
      StudySchedule.new(lesson.course.user).record_outcome!(lesson.study_session, outcome: outcome)
    end

    def exercise_exists
      errors.add(:exercise_index, "is not a task in this lesson") unless exercise.is_a?(Hash) && exercise["question"].present? && exercise["answer"].present?
      if previous_attempt && (!previous_attempt.follow_up? || previous_attempt.lesson_id != lesson_id || previous_attempt.lesson_revision_id != lesson_revision_id || previous_attempt.exercise_index != exercise_index)
        errors.add(:previous_attempt, "is not a follow-up for this lesson task")
      end
      errors.add(:lesson_revision, "belongs to a different lesson") unless lesson_revision.lesson_id == lesson_id
    end
end
