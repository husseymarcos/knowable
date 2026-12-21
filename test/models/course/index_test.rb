require "test_helper"

class Course::IndexTest < ActiveSupport::TestCase
  setup do
    @course = courses(:physics)
  end

  test "indexing a material extracts, chunks, and creates vector embeddings" do
    material = create_material(@course, filename: "lecture.txt", content: "Kinematics is the study of motion. " * 50)

    @course.index.index(material)

    assert_operator material.material_chunks.count, :>=, 1
    chunk = material.material_chunks.first
    assert_equal 1, embedding_count_for(chunk)
  end

  test "removing a material batch-deletes chunks and vector embeddings" do
    material = create_material(@course, filename: "gravity.txt", content: "Gravitational force attracts objects.")
    @course.index.index(material)
    chunk = material.material_chunks.first
    assert_equal 1, embedding_count_for(chunk)

    @course.index.remove(material)

    assert_equal 0, material.material_chunks.count
    assert_equal 0, embedding_count_for(chunk)
  end

  test "indexing more than five thousand chunks inserts them in bounded batches" do
    material = create_material(@course, filename: "many.txt", content: "text")
    chunks = Array.new(5_001) { |index| { content: "chunk #{index}", position: index, page: nil } }
    index = @course.index
    index.define_singleton_method(:chunks_for) { |_material| chunks }
    embeddings = Object.new
    embeddings.define_singleton_method(:embed) { |inputs| Array.new(inputs.length) }

    index.stub(:embeddings, embeddings) do
      VectorStore.stub(:store!, ->(**_) { }) do
        index.index(material)
      end
    end

    assert material.reload.ready?
    assert_equal 5_001, material.material_chunks.count
  end

  test "removing more than five thousand chunks deletes their vectors in bounded batches" do
    material = create_material(@course, filename: "many.txt", content: "text")
    now = Time.current
    rows = Array.new(33_000) do |index|
      { course_id: @course.id, content: "chunk #{index}", position: index, created_at: now, updated_at: now }
    end
    rows.each_slice(500) { |batch| material.material_chunks.insert_all!(batch) }

    assert_operator material.material_chunks.count, :>, 5_000

    @course.index.remove(material)

    assert_equal 0, material.material_chunks.count
  end

  test "search returns only the nearest requested chunks from this course" do
    nearest, farther = [[@course, 0.9], [@course, 0.5], [courses(:compilers), 1.0]].map do |course, value|
      material = create_material(course)
      chunk = material.material_chunks.create!(course: course, content: "Course notes", position: 0)
      VectorStore.store!(chunk_id: chunk.id, course_id: course.id, embedding: [value, 1.0 - value] + Array.new(1_534, 0.0))
      chunk
    end

    stub_embeddings([[1.0, 0.0] + Array.new(1_534, 0.0)]) do
      assert_equal [nearest], @course.index.search("quantum", limit: 1)
      assert_equal [nearest, farther], @course.index.search("quantum", limit: 2)
    end
  end

  test "notes_for formats coursework text with sources and page headers" do
    material = create_material(@course, filename: "Lab #1: notes.txt", content: "Newtonian mechanics.")
    material.material_chunks.create!(course: @course, content: "Newtonian mechanics.", position: 0, page: 3)

    notes = @course.index.notes_for([ material.id ])

    assert_includes notes.text, "Source: Lab #1- notes.txt"
    assert_includes notes.text, "Newtonian mechanics."
    assert_includes notes.text, "Page: 3"
    assert_equal [ Course::Index::Source.new(material_id: material.id, filename: "Lab #1- notes.txt") ], notes.sources
  end

  test "notes reconstruct exact indexed text once per source page" do
    material = create_material(@course, filename: "overlap.txt")
    text = (0...4300).map { |i| (65 + i % 26).chr }.join
    Course::Index.chunk_segments([{ text: text, page: 1 }]).each do |attrs|
      material.material_chunks.create!(course: @course, **attrs)
    end
    material.material_chunks.create!(course: @course, content: text, position: 0, page: 2)

    assert_equal "Source: overlap.txt\nPage: 1\n#{text}\n\n---\n\nSource: overlap.txt\nPage: 2\n#{text}", @course.index.notes_for([material.id]).text
  end

  test "notes preserve gaps mismatches and unusual positions" do
    material = create_material(@course, filename: "boundaries.txt")
    [[0, "abcdef"], [4, "XYgh"], [12, "ghij"], [13, "different"], [13, "different"]].each do |position, content|
      material.material_chunks.create!(course: @course, content: content, position: position)
    end

    assert_equal "Source: boundaries.txt\nabcdef\n\nXYgh\n\nghij\n\ndifferent\n\ndifferent", @course.index.notes_for([material.id]).text
  end

  test "notes keep separators around empty chunks" do
    material = create_material(@course, filename: "empty.txt")
    [[0, "abc"], [10, ""], [20, "def"]].each do |position, content|
      material.material_chunks.create!(course: @course, content: content, position: position)
    end

    assert_equal "Source: empty.txt\nabc\n\n\n\ndef", @course.index.notes_for([material.id]).text
  end

  test "notes keep page and source ordering across materials" do
    first = create_material(@course, filename: "first.txt")
    second = create_material(@course, filename: "second.txt")
    first.material_chunks.create!(course: @course, content: "Alpha", position: 0, page: 2)
    first.material_chunks.create!(course: @course, content: "Beta", position: 0, page: 1)
    second.material_chunks.create!(course: @course, content: "Gamma", position: 0)

    notes = @course.index.notes_for([ first.id, second.id ])

    assert_equal "Source: first.txt\nPage: 1\nBeta\n\n---\n\nSource: first.txt\nPage: 2\nAlpha\n\n---\n\nSource: second.txt\nGamma", notes.text
    assert_equal [ Course::Index::Source.new(material_id: first.id, filename: "first.txt"),
      Course::Index::Source.new(material_id: second.id, filename: "second.txt") ], notes.sources
  end

  test "notes join adjacent chunks and remove only the exact positioned overlap" do
    material = create_material(@course, filename: "adjacent.txt")
    [[0, "abcdef"], [4, "efgh"], [8, "ij"]].each do |position, content|
      material.material_chunks.create!(course: @course, content: content, position: position)
    end

    assert_equal "Source: adjacent.txt\nabcdefghij", @course.index.notes_for([material.id]).text
  end

  test "Unicode chunks preserve characters overlap and offsets at window boundaries" do
    ["á", "力", "🧪", "Aé力🧪\n"].each do |alphabet|
      [1, 1299, 1300, 1301, 1499, 1500, 1501, 2600, 6001, 12001].each do |length|
        text = (alphabet * (length / alphabet.length + 1))[0, length].strip
        chunks = Course::Index.chunk_segments([{ text: text, page: 7 }])

        assert_equal (0...text.length).step(1300).to_a, chunks.map { |chunk| chunk[:position] }
        chunks.each do |chunk|
          assert_equal text[chunk[:position], 1500], chunk[:content]
          assert_predicate chunk[:content], :valid_encoding?
          assert_equal 7, chunk[:page]
        end
        rebuilt = chunks.first[:content] + chunks.drop(1).map { |chunk| chunk[:content][200..].to_s }.join
        assert_equal text, rebuilt
      end
    end
  end

  test "chunking preserves segment order page identity and trimming" do
    segments = [{ text: nil, page: 1 }, { text: " \n", page: 2 },
      { text: "  Energía 🧪\n力  ", page: 3 }, { text: " Notes ", page: nil }]

    assert_equal [{ content: "Energía 🧪\n力", position: 0, page: 3 },
      { content: "Notes", position: 0, page: nil }], Course::Index.chunk_segments(segments)
  end

  private
    def embedding_count_for(chunk)
      MaterialChunk.connection.select_value(
        "SELECT COUNT(*) FROM chunk_embeddings WHERE chunk_id = ?",
        "COUNT(*)",
        [ chunk.id ]
      )
    end
end
