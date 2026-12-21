require "test_helper"

class MaterialChunkTest < ActiveSupport::TestCase
  test "destroying a chunk removes its stored embedding" do
    chunk = chunk_for(courses(:physics), "Gravity", 0.8)

    assert_equal 1, embedding_count_for(chunk)

    chunk.destroy!

    assert_equal 0, embedding_count_for(chunk)
  end

  test "search returns the nearest chunks from one course" do
    physics = courses(:physics)
    nearest = chunk_for(physics, "Gravity", 1.0)
    farther = chunk_for(physics, "Waves", 0.5)
    chunk_for(courses(:compilers), "Parsing", 1.0)

    stub_embeddings([ vector(1.0) ]) do
      assert_equal [ nearest, farther ], physics.search_material_chunks("falling objects")
    end
  end

  private
    def chunk_for(course, content, value)
      material = create_material(course, filename: "#{content}.txt", content: content)
      chunk = material.material_chunks.create!(course: course, content: content, position: 0)
      chunk.store_embedding!(vector(value))
      chunk
    end

    def vector(value)
      [ value, 1.0 - value ] + Array.new(1_534, 0.0)
    end

    def embedding_count_for(chunk)
      MaterialChunk.connection.select_value(
        "SELECT COUNT(*) FROM chunk_embeddings WHERE chunk_id = ?",
        "COUNT(*)",
        [ chunk.id ]
      )
    end
end
