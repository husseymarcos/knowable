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

  after_create_commit :enqueue_lesson_preparation, if: -> { learning_path.ready? }

  def self.publish!(learning_path, milestones:, start: 0)
    return if milestones.empty?

    learning_path.course.user.with_lock do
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
  private
    def enqueue_lesson_preparation
      PrepareLessonsJob.perform_later(learning_path)
    end

    def reindex_lesson_search
      lesson&.current_revision&.then { LessonSearch.index(_1) }
    end
end
