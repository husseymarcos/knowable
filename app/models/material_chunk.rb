class MaterialChunk < ApplicationRecord
  belongs_to :material
  belongs_to :course

  after_destroy { VectorStore.remove(id) }

  def store_embedding!(embedding)
    VectorStore.store!(chunk_id: id, course_id: course_id, embedding: embedding)
  end
end
