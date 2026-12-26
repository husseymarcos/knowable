require "test_helper"

class VectorStoreTest < ActiveSupport::TestCase
  test "store_all! with no rows is a no-op" do
    assert_nothing_raised { VectorStore.store_all!([]) }
    assert_empty VectorStore.nearest(vector(1.0), courses(:physics).id, k: 10)
  end

  test "store_all! stores a single row" do
    course = courses(:physics)

    VectorStore.store_all!([ row(chunk_id: 1_000_001, course_id: course.id, value: 1.0) ])

    assert_equal [ 1_000_001 ], VectorStore.nearest(vector(1.0), course.id, k: 10)
  end

  test "store_all! stores an exact batch boundary of rows" do
    course = courses(:physics)
    rows = Array.new(VectorStore::BATCH_SIZE) { |index| row(chunk_id: 1_010_000 + index, course_id: course.id, value: 1.0) }

    VectorStore.store_all!(rows)

    assert_equal rows.map { |attributes| attributes[:chunk_id] }.sort,
      VectorStore.nearest(vector(1.0), course.id, k: rows.size).sort
  end

  test "store_all! stores rows beyond one batch and search returns them" do
    course = courses(:physics)
    count = VectorStore::BATCH_SIZE + 1
    rows = Array.new(count) { |index| row(chunk_id: 1_020_000 + index, course_id: course.id, value: 1.0) }

    VectorStore.store_all!(rows)

    assert_equal rows.map { |attributes| attributes[:chunk_id] }.sort,
      VectorStore.nearest(vector(1.0), course.id, k: count).sort
    assert_empty VectorStore.nearest(vector(1.0), courses(:compilers).id, k: count)
  end

  private
    def row(chunk_id:, course_id:, value:)
      { chunk_id: chunk_id, course_id: course_id, embedding: vector(value) }
    end

    def vector(value)
      [ value, 1.0 - value ] + Array.new(1_534, 0.0)
    end
end
