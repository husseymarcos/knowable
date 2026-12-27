# All raw sqlite-vec access lives here. Chunks are float32 vectors.
module VectorStore
  module_function

  BATCH_SIZE = 250

  def store!(chunk_id:, course_id:, embedding:)
    execute("INSERT OR REPLACE INTO chunk_embeddings(chunk_id, embedding, course_id) VALUES (?, ?, ?)", [ chunk_id, pack(embedding), course_id ])
  end

  def store_all!(rows)
    rows.each_slice(BATCH_SIZE) do |batch|
      placeholders = batch.map { "(?, ?, ?)" }.join(", ")
      binds = batch.flat_map do |row|
        [ row.fetch(:chunk_id), pack(row.fetch(:embedding)), row.fetch(:course_id) ]
      end
      execute("INSERT OR REPLACE INTO chunk_embeddings(chunk_id, embedding, course_id) VALUES #{placeholders}", binds)
    end
  end

  def remove(chunk_id)
    execute("DELETE FROM chunk_embeddings WHERE chunk_id = ?", [ chunk_id ])
  end

  def remove_chunks(chunk_ids)
    chunk_ids.each_slice(500) do |batch|
      placeholders = batch.map { "?" }.join(", ")
      execute("DELETE FROM chunk_embeddings WHERE chunk_id IN (#{placeholders})", batch)
    end
  end

  def nearest(embedding, course_id, k: 10)
    execute(
      "SELECT chunk_id FROM chunk_embeddings WHERE embedding MATCH ? AND course_id = ? AND k = ? ORDER BY distance",
      [ pack(embedding), course_id, k ]
    ).map { |row| row.fetch("chunk_id") }
  end

  private_class_method def self.execute(sql, binds)
    ApplicationRecord.connection.raw_connection.execute(sql, binds)
  end

  private_class_method def self.pack(vector)
    vector.pack("f*")
  end
end
