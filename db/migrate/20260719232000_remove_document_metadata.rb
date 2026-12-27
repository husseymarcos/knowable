class RemoveDocumentMetadata < ActiveRecord::Migration[8.1]
  def up
    unattached_documents = select_value(<<~SQL).to_i
      SELECT COUNT(*) FROM documents
      WHERE NOT EXISTS (
        SELECT 1 FROM active_storage_attachments
        WHERE record_type = 'Document'
          AND record_id = documents.id
          AND name = 'file'
      )
    SQL
    raise "Attach files to all documents before removing cached metadata" if unattached_documents.positive?

    remove_columns :documents, :filename, :mime_type, :size_bytes
  end

  def down
    add_column :documents, :filename, :string
    add_column :documents, :mime_type, :string
    add_column :documents, :size_bytes, :integer

    # Each cached value came from the attached blob; restore them together so
    # the three subqueries cannot drift apart.
    { filename: "filename", mime_type: "content_type", size_bytes: "byte_size" }.each do |column, blob_column|
      execute <<~SQL
        UPDATE documents SET
          #{column} = (
            SELECT active_storage_blobs.#{blob_column}
            FROM active_storage_attachments
            JOIN active_storage_blobs ON active_storage_blobs.id = active_storage_attachments.blob_id
            WHERE active_storage_attachments.record_type = 'Document'
              AND active_storage_attachments.record_id = documents.id
              AND active_storage_attachments.name = 'file'
          )
      SQL
    end

    change_column_null :documents, :filename, false
  end
end
