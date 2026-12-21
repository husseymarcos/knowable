class ReplaceStudySessionsAndDocuments < ActiveRecord::Migration[8.1]
  def up
    add_reference :messages, :study_guide, foreign_key: true
    execute <<~SQL
      UPDATE messages
      SET study_guide_id = (
        SELECT study_guide_id FROM study_sessions
        WHERE study_sessions.id = messages.study_session_id
      )
    SQL

    orphaned_messages = select_value("SELECT COUNT(*) FROM messages WHERE study_guide_id IS NULL").to_i
    raise "Assign every message to a study guide before removing study sessions" if orphaned_messages.positive?

    change_column_null :messages, :study_guide_id, false
    remove_reference :messages, :study_session, foreign_key: true
    drop_table :study_sessions

    rename_table :documents, :materials
    rename_table :document_chunks, :material_chunks
    rename_column :material_chunks, :document_id, :material_id
    rename_column :citations, :document_id, :material_id
    rename_column :citations, :document_chunk_id, :material_chunk_id
    execute "UPDATE active_storage_attachments SET record_type = 'Material' WHERE record_type = 'Document'"
  end

  def down
    execute "UPDATE active_storage_attachments SET record_type = 'Document' WHERE record_type = 'Material'"
    rename_column :citations, :material_chunk_id, :document_chunk_id
    rename_column :citations, :material_id, :document_id
    rename_column :material_chunks, :material_id, :document_id
    rename_table :material_chunks, :document_chunks
    rename_table :materials, :documents

    create_table :study_sessions do |t|
      t.references :course, null: false, foreign_key: true
      t.references :study_guide, foreign_key: true, index: { unique: true }
      t.string :title
      t.timestamps
    end
    execute <<~SQL
      INSERT INTO study_sessions (course_id, study_guide_id, title, created_at, updated_at)
      SELECT study_guides.course_id, study_guides.id, 'Questions about ' || COALESCE(study_guides.title, 'study guide'), CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
      FROM study_guides
      WHERE EXISTS (SELECT 1 FROM messages WHERE messages.study_guide_id = study_guides.id)
    SQL

    add_reference :messages, :study_session, foreign_key: true
    execute <<~SQL
      UPDATE messages
      SET study_session_id = (
        SELECT id FROM study_sessions
        WHERE study_sessions.study_guide_id = messages.study_guide_id
      )
    SQL
    change_column_null :messages, :study_session_id, false
    remove_reference :messages, :study_guide, foreign_key: true
  end
end
