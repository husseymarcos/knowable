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

    execute <<~SQL
      UPDATE documents SET
        filename = (
          SELECT active_storage_blobs.filename
          FROM active_storage_attachments
          JOIN active_storage_blobs ON active_storage_blobs.id = active_storage_attachments.blob_id
          WHERE active_storage_attachments.record_type = 'Document'
            AND active_storage_attachments.record_id = documents.id
            AND active_storage_attachments.name = 'file'
        ),
        mime_type = (
          SELECT active_storage_blobs.content_type
          FROM active_storage_attachments
          JOIN active_storage_blobs ON active_storage_blobs.id = active_storage_attachments.blob_id
          WHERE active_storage_attachments.record_type = 'Document'
            AND active_storage_attachments.record_id = documents.id
            AND active_storage_attachments.name = 'file'
        ),
        size_bytes = (
          SELECT active_storage_blobs.byte_size
          FROM active_storage_attachments
          JOIN active_storage_blobs ON active_storage_blobs.id = active_storage_attachments.blob_id
          WHERE active_storage_attachments.record_type = 'Document'
            AND active_storage_attachments.record_id = documents.id
            AND active_storage_attachments.name = 'file'
        )
    SQL

    change_column_null :documents, :filename, false
  end
end
