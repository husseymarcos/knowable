class StudySession < ApplicationRecord
  include ScheduleInput
  belongs_to :learning_path
  has_one :lesson, dependent: :destroy
  has_one :lesson_card, -> { select(:id, :study_session_id, :title, :status) }, class_name: "Lesson"
  delegate :course, to: :learning_path
  validates :topic, presence: true, length: { maximum: 200 }
  validates :minutes, numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: 120 }
  validates :purpose, inclusion: { in: %w[learn practice review] }
  schedule_inputs %w[id learning_path_id position minutes purpose completed_at not_before scheduled_on], owner: -> { course.user }
  after_update :reindex_lesson_search, if: -> { saved_change_to_topic? }
  scope :unfinished, -> { where(completed_at: nil) }
  scope :chronological, -> { order(:scheduled_on, :position, :id) }

  def plan_position = [ scheduled_on || Date.new(9999), position, id ]

  # Narrow preload of each session's learning path and its course, one level
  # at a time: a single Preloader scope would merge into every branch.
  # Callers select only the columns their surface reads (milestones for the
  # path views, priority_position for the planner, identity for the
  # calendar); records whose path is already loaded are skipped, so
  # injected sessions carrying their path cost no extra query. The planner
  # also needs each course's exams (dates/positions for deadlines).
  def self.preload_context(records, path_columns:, course_columns: [], with_exams: false)
    records = records.to_a
    return records if records.empty?

    ActiveRecord::Associations::Preloader.new(records: records, associations: :learning_path, scope: LearningPath.select(*path_columns)).call
    paths = records.map(&:learning_path).compact.uniq(&:id)
    if course_columns.any?
      ActiveRecord::Associations::Preloader.new(records: paths, associations: :course, scope: Course.select(*course_columns)).call
    end
    if with_exams
      courses = paths.map(&:course).compact.uniq(&:id)
      ActiveRecord::Associations::Preloader.new(records: courses, associations: :exams, scope: Exam.select(:id, :course_id, :date, :positions)).call
    end
    records
  end

  # Learning paths whose publish defers lesson preparation to the transaction
  # commit, so a publish enqueues once instead of once per session.
  PUBLISH_PENDING_KEY = :study_session_publish_pending
  private_constant :PUBLISH_PENDING_KEY

  after_create_commit :enqueue_lesson_preparation, if: -> { learning_path.ready? }

  def self.publish!(learning_path, milestones:, start: 0)
    return if milestones.empty?

    learning_path.course.user.with_lock do
      defer_lesson_preparation(learning_path)
      StudySchedule.batch do
        milestones.each_with_index do |item, index|
          create!(learning_path: learning_path, position: start + index, topic: item.fetch("title"), minutes: item.fetch("minutes"))
        end
      end
    end
  end

  def prepare_lesson!
    with_lock { lesson || create_lesson!(title: topic) }
  end

  def completed? = completed_at.present?

  # The plan's notes for this topic: why it comes now and which of the student's files it draws on.
  def milestone = learning_path.milestones[position] || {}

  def sources = Array(milestone["sources"])

  def original_scheduled_on
    date = schedule_history.filter_map { |change| change["from"] || change["to"] }.first
    date ? Date.iso8601(date) : scheduled_on
  end

  def assign_date!(date)
    return if scheduled_on == date
    history = schedule_history + [ History.entry(from: scheduled_on, to: date) ]
    update!(scheduled_on: date, schedule_history: history)
  end

  def self.publish_pending?(learning_path_id) = publish_pending.key?(learning_path_id)

  def self.publish_pending = ActiveSupport::IsolatedExecutionState[PUBLISH_PENDING_KEY] ||= {}

  private_class_method :publish_pending

  # Suppresses the per-session enqueue for this path and enqueues once when
  # the outermost transaction commits. Callbacks registered on a nested
  # transaction move to its parent, so the enqueue runs after the publish's
  # whole transaction (including generation's ready flip, which happens
  # after the publish block) has committed; a rollback enqueues none.
  def self.defer_lesson_preparation(learning_path)
    pending = publish_pending
    return if pending.key?(learning_path.id)

    pending[learning_path.id] = true
    transaction = connection.current_transaction
    transaction.after_commit do
      pending.delete(learning_path.id)
      enqueue_published_preparation(learning_path)
    end
    transaction.after_rollback { pending.delete(learning_path.id) }
  end
  private_class_method :defer_lesson_preparation

  def self.enqueue_published_preparation(learning_path)
    PrepareLessonsJob.perform_later(learning_path) if learning_path.reload.ready?
  rescue ActiveRecord::RecordNotFound
    nil
  end
  private_class_method :enqueue_published_preparation

  private
    def enqueue_lesson_preparation
      return if self.class.publish_pending?(learning_path.id)

      PrepareLessonsJob.perform_later(learning_path)
    end

    def reindex_lesson_search
      lesson&.current_revision&.then { LessonSearch.index(_1) }
    end
end
