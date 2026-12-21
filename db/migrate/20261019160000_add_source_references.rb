class AddSourceReferences < ActiveRecord::Migration[8.1]
  # The documents generated before this migration keep their citation links: their
  # stored prose cannot be regenerated, so the references are rebuilt from the
  # materials each document recorded (or, when it recorded none, from the course).
  def up
    add_column :learning_paths, :source_references, :json, default: [], null: false
    add_column :lessons, :source_references, :json, default: [], null: false
    add_column :coursework_updates, :source_references, :json, default: [], null: false

    say_with_time "Backfilling source references" do
      select_all("SELECT id, course_id, material_ids FROM learning_paths").each do |path|
        write_references("learning_paths", path["id"], references_for(path["course_id"], path["material_ids"]))
      end

      select_all(<<~SQL).each do |update|
        SELECT coursework_updates.id, learning_paths.course_id, coursework_updates.material_ids
        FROM coursework_updates
        JOIN learning_paths ON learning_paths.id = coursework_updates.learning_path_id
      SQL
        write_references("coursework_updates", update["id"], references_for(update["course_id"], update["material_ids"]))
      end

      execute(<<~SQL)
        UPDATE lessons SET source_references = (
          SELECT learning_paths.source_references
          FROM study_sessions
          JOIN learning_paths ON learning_paths.id = study_sessions.learning_path_id
          WHERE study_sessions.id = lessons.study_session_id
        )
      SQL
    end
  end

  def down
    remove_column :learning_paths, :source_references
    remove_column :lessons, :source_references
    remove_column :coursework_updates, :source_references
  end

  private
    def references_for(course_id, material_ids)
      ids = Array(JSON.parse(material_ids.presence || "[]"))
      scope = ids.any? ? "AND materials.id IN (#{ids.map { |id| connection.quote(id) }.join(',')})" : ""
      select_all(<<~SQL).map do |material|
        SELECT materials.id, active_storage_blobs.filename
        FROM materials
        JOIN active_storage_attachments ON active_storage_attachments.record_type = 'Material'
          AND active_storage_attachments.record_id = materials.id
          AND active_storage_attachments.name = 'file'
        JOIN active_storage_blobs ON active_storage_blobs.id = active_storage_attachments.blob_id
        WHERE materials.course_id = #{connection.quote(course_id)} AND materials.status = 'ready' #{scope}
      SQL
        { material_id: material["id"], filename: material["filename"] }
      end
    end

    def write_references(table, id, references)
      return if references.empty?

      execute("UPDATE #{table} SET source_references = #{connection.quote(references.to_json)} WHERE id = #{connection.quote(id)}")
    end
end
