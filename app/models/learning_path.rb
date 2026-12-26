class LearningPath < ApplicationRecord
  include Generatable
  include ScheduleInput
  belongs_to :course
  has_many :study_sessions, dependent: :destroy
  has_many :coursework_updates, dependent: :destroy
  enum :status, { pending: "pending", generating: "generating", ready: "ready", error: "error" }, validate: true
  validates :course_id, uniqueness: true
  validates :topic, length: { maximum: 500 }
  schedule_inputs %w[priority_position], owner: -> { course.user }, on: :update
  before_update -> { presentation.invalidate }, if: :will_save_change_to_milestones?
  # No automatic map generation: nothing renders presentation_html (the study-map
  # reader retired with the learning-path show redirect), so enqueueing an LLM
  # generation on every publish/update was pure waste. Manual retry still works.

  Sources = Data.define(:notes, :resources)

  # Unfinished sessions with no lesson yet that are due on or before the date.
  def lessons_to_prepare_through(date)
    study_sessions.unfinished.where.missing(:lesson).where(scheduled_on: ..date)
  end

  def ordered_sessions(sessions = study_sessions)
    sessions.sort_by(&:plan_position)
  end

  def sessions_around(session, sessions = study_sessions)
    unless sessions.is_a?(ActiveRecord::Relation)
      ordered = ordered_sessions(sessions)
      index = ordered.index(session)
      return [ nil, nil ] unless index

      return [ (ordered[index - 1] if index.positive?), ordered[index + 1] ]
    end

    ordered_ids = sessions.pluck(:scheduled_on, :position, :id)
      .sort_by { |scheduled_on, position, id| [ scheduled_on || Date.new(9999), position, id ] }
      .map(&:last)
    index = ordered_ids.index(session.id)
    return [ nil, nil ] unless index

    previous_id = ordered_ids[index - 1] if index.positive?
    next_id = ordered_ids[index + 1]
    neighbours = StudySession.includes(:lesson_card).where(id: [ previous_id, next_id ].compact).index_by(&:id)
    [ neighbours[previous_id], neighbours[next_id] ]
  end

  def generate!
    run!(:generating) do
      source = sources_for_generation
      notes = source.notes
      raise Generatable::UserError, "Add processed coursework to build your study path." if notes.text.blank?
      raise Generatable::UserError, "Choose fewer materials for this study path." if notes.text.length > Summary::MAX_SOURCE_LENGTH

      result = Ai::Teaching.path(assessments: course.assessment_context, notes: notes.text, topic: topic.presence || course.name, language: course.language)
      items = self.class.normalize_milestones(result.fetch("milestones"))
      publish! do
        update!(milestones: items, source_notes: notes.text, source_references: notes.sources.map(&:to_h), resources: source.resources)
        StudySession.publish!(self, milestones: items)
      end
    end
    Synchronization.new(course).generated!(self)
  end

  # Digest of everything Today re-renders while a plan is preparing: each
  # path's raw status, the state Today actually shows for it (an error, or a
  # path stuck in flight past STALE_AFTER, needs attention with no write), its
  # updated_at, and whether it carries an error message. Rows are
  # [course_id, id, status, updated_at, error_message] quintuples, so the
  # signature endpoint and Today's baseline can both feed it from one pluck.
  # Sessions need no count of their own: they are published in the same
  # transaction that flips a path to ready (or updates its milestones), so
  # every visible lesson change moves one of these columns too.
  def self.signature_for(rows, now: Time.current)
    stale_before = now - Generatable::STALE_AFTER
    needs_attention = ->(status, updated_at) { status == "error" || (%w[pending generating].include?(status) && updated_at.present? && updated_at < stale_before) }

    entries = rows.sort_by { |course_id, id, _status, _updated_at, _error_message| [ course_id.to_i, id.to_i ] }.map do |course_id, id, status, updated_at, error_message|
      effective = if status == "ready"
                    "ready"
      elsif needs_attention.call(status, updated_at)
                    "needs_attention"
      else
                    "preparing"
      end
      "#{course_id}:#{id}:#{status}:#{effective}:#{updated_at&.iso8601(6)}:#{error_message.present?}"
    end

    Digest::SHA256.hexdigest(entries.join("|"))
  end

  def self.preparing_signature_for(user, now: Time.current)
    rows = joins("JOIN courses ON courses.id = learning_paths.course_id")
      .where(courses: { user_id: user.id })
      .order("courses.id", "learning_paths.id")
      .pluck("courses.id", "learning_paths.id", "learning_paths.status", "learning_paths.updated_at", "learning_paths.error_message")
    signature_for(rows, now: now)
  end

  def presentation = Presentation.new(self)

  def retry_later
    ready? ? presentation.retry_later : super
  end

  def self.normalize_milestones(items)
    raise Generatable::UserError, "Nova returned an incomplete path. Please retry." unless items.is_a?(Array) && items.size.between?(1, 30)
    items.map do |item|
      title = item.fetch("title").to_s.strip.first(200)
      raise Generatable::UserError, "Nova returned an unnamed topic." if title.blank?
      { "title" => title, "minutes" => item.fetch("minutes", 15).to_i.clamp(5, 60), "reason" => item["reason"].to_s.first(500), "sources" => Array(item["sources"]).map { |source| source.to_s.first(200) } }
    end
  end

  def generate_later
    super if material_ids.present? || topic.present?
  end

  private
    def sources_for_generation
      notes = course.index.notes_for(material_ids)
      return Sources.new(notes: notes, resources: []) if notes.text.present? || topic.blank?

      research = Ai::Research.discover(topic)
      Sources.new(
        notes: Course::Index::Notes.new(text: research.fetch("notes"), sources: []),
        resources: research.fetch("resources")
      )
    end
end
