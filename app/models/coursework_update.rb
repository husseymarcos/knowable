class CourseworkUpdate < ApplicationRecord
  include Generatable
  belongs_to :learning_path
  enum :status, { pending: "pending", generating: "generating", ready: "ready", error: "error" }, validate: true

  def generate!
    run!(:generating) do
      index = learning_path.course.index
      notes = index.notes_for(material_ids)
      over_limit = !index.notes_within_limit?(combined_material_ids, Summary::MAX_SOURCE_LENGTH) &&
        index.notes_for(combined_material_ids).text.length > Summary::MAX_SOURCE_LENGTH
      raise Generatable::UserError, "Choose fewer materials for this update." if over_limit
      raise Generatable::UserError, "Choose processed coursework." if notes.text.blank?
      existing = learning_path.milestones.map { |item| item.fetch("title") }
      result = Ai::Teaching.path(assessments: learning_path.course.assessment_context, notes: "Already planned topics (preserve these; propose only additional topics): #{existing.join('; ')}\n\n#{notes.text}", topic: learning_path.course.name, language: learning_path.course.language)
      items = LearningPath.normalize_milestones(result.fetch("milestones"))
      additions = items.reject { |item| existing.any? { |title| title.casecmp?(item.fetch("title")) } }
      publish! { update!(source_notes: notes.text, source_references: notes.sources.map(&:to_h), milestones: additions) }
    end
    LearningPath::Synchronization.new(learning_path.course).generated!(self)
  end

  def apply!
    LearningPath::Synchronization.new(learning_path.course).apply!(self)
  end

  private
    def combined_material_ids
      retained_ids = learning_path.course.materials.ready.where(id: learning_path.material_ids).ids
      (retained_ids | material_ids).sort
    end
end
