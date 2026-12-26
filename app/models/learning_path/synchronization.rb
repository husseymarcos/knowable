class LearningPath::Synchronization
  Result = Data.define(:status) do
    def self.invalid = new(status: :invalid)
    def self.created = new(status: :created)
    def self.unchanged = new(status: :unchanged)
    def self.updating = new(status: :updating)
    def self.proposed = new(status: :proposed)

    def invalid? = status == :invalid
  end

  def initialize(course)
    @course = course
  end

  def sync!(material_ids: nil, automatic: true)
    reconcile = material_ids.nil?
    return Result.unchanged if reconcile && settled_without_lock?

    @course.with_lock do
      selected = selection_for(material_ids)
      return Result.invalid unless selected

      ids = selected.order(:id).ids
      path = @course.learning_path
      return create_path(ids) unless path
      return Result.unchanged if settled?(path, ids, reconcile)

      refresh(path, ids, automatic)
    end
  end

  def generated!(generation)
    return unless generation.reload.ready?

    case generation
    when LearningPath
      # Publishing the generated sessions already enqueued preparation once,
      # after the outermost transaction committed (see StudySession.publish!).
      sync!
    when CourseworkUpdate
      apply_automatic!(generation) if generation.automatic?
    end
  end

  def apply!(update)
    path = update.learning_path
    path.with_lock do
      update.reload
      return unless update.ready?
      next if update.applied_at.present?

      existing_titles = path.milestones.map { |item| item.fetch("title").downcase }
      additions = update.milestones.reject { |item| existing_titles.include?(item.fetch("title").downcase) }
      context = publication_context(path, update)
      start = path.milestones.size
      StudySession.publish!(path, milestones: additions, start: start)
      path.update!(milestones: path.milestones + additions, **context)
      update.update!(applied_at: Time.current)
    end
    sync! if update.automatic?
  end

  private
    def apply_automatic!(update)
      apply!(update)
    rescue StandardError => error
      update.fail!(error)
      raise
    end

    def selection_for(material_ids)
      material_ids.nil? ? @course.materials.ready.order(:id) : selection(material_ids)
    end

    def create_path(ids)
      @course.create_learning_path!(material_ids: ids)
      Result.created
    end

    def settled?(path, ids, reconcile)
      return false unless reconcile

      ids.empty? || (path.ready? && path.material_ids.sort == ids) ||
        (path.ready? && pending_automatic_update?(path))
    end

    def settled_without_lock?
      return false if @course.association(:learning_path).loaded?

      LearningPath.uncached do
        query = LearningPath.sanitize_sql_array([ <<~SQL.squish, @course.id ])
          SELECT status, material_ids,
            (SELECT group_concat(id, ',' ORDER BY id) FROM materials
             WHERE materials.course_id = learning_paths.course_id AND materials.status = 'ready')
          FROM learning_paths WHERE course_id = ? LIMIT 1
        SQL
        status, stored_ids, signature = LearningPath.connection.select_rows(query).first || []
        status == "ready" && stored_ids == "[#{signature}]"
      end
    end

    def refresh(path, ids, automatic)
      if path.ready?
        path.coursework_updates.create!(material_ids: ids, automatic: automatic)
        automatic ? Result.updating : Result.proposed
      elsif path.error? || (path.pending? && path.generation_token.blank?)
        path.update!(material_ids: ids, status: :pending, error_message: nil)
        path.generate_later
        Result.updating
      else
        Result.unchanged
      end
    end

    def publication_context(path, update)
      retained_ids = @course.materials.ready.where(id: path.material_ids).ids
      ids = (retained_ids | update.material_ids).sort
      return { material_ids: update.material_ids, source_notes: update.source_notes, source_references: update.source_references } if ids == update.material_ids.sort

      notes = @course.index.notes_for(ids)
      raise Generatable::UserError, "Choose fewer materials for this update." if notes.text.length > Summary::MAX_SOURCE_LENGTH

      { material_ids: ids, source_notes: notes.text, source_references: notes.sources.map(&:to_h) }
    end

    def selection(requested_ids)
      ids = Array(requested_ids).compact_blank.map(&:to_i).uniq
      materials = @course.materials.ready
      materials = materials.where(id: ids) if ids.any?
      return if materials.empty? || (ids.any? && materials.count != ids.size)

      materials
    end

    def pending_automatic_update?(path)
      path.coursework_updates.where(automatic: true, applied_at: nil).where(status: %i[pending generating ready]).exists?
    end
end
