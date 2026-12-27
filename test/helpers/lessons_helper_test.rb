require "test_helper"

class LessonsHelperTest < ActionView::TestCase
  # lesson_reader_html links citations through CitationsHelper, which views
  # include alongside LessonsHelper but this test case must add explicitly.
  include CitationsHelper

  setup do
    @course = courses(:physics)
    @material = create_material(@course, filename: "notes.pdf", status: :ready)
    @other_material = create_material(@course, filename: "forces.pdf", status: :ready)
  end

  # Existential cache-key identity: the narrow ids resolution must produce
  # exactly the { filename => id } hash the full lookup used to key on, for
  # every shape of recorded references, or a warm entry would be missed (or
  # worse, a stale one served under the wrong key).
  test "narrow ids equal the full lookup ids for normal, blank, ambiguous, foreign and missing references" do
    duplicate = create_material(@course, filename: "notes.pdf", status: :ready)
    foreign = create_material(courses(:compilers), filename: "private.pdf", status: :ready)
    scenarios = {
      "normal cited set" => [
        [
          { "material_id" => @material.id, "filename" => "notes.pdf" },
          { "material_id" => @other_material.id, "filename" => "forces.pdf" }
        ],
        { "notes.pdf" => @material.id, "forces.pdf" => @other_material.id }
      ],
      "blank filename" => [
        [
          { "material_id" => @material.id, "filename" => "" },
          { "material_id" => @other_material.id, "filename" => "forces.pdf" }
        ],
        { "forces.pdf" => @other_material.id }
      ],
      "nil filename" => [
        [ { "material_id" => @material.id, "filename" => nil } ],
        {}
      ],
      "ambiguous duplicate filename" => [
        [
          { "material_id" => @material.id, "filename" => "notes.pdf" },
          { "material_id" => duplicate.id, "filename" => "notes.pdf" },
          { "material_id" => @other_material.id, "filename" => "forces.pdf" }
        ],
        { "forces.pdf" => @other_material.id }
      ],
      "other-course material" => [
        [
          { "material_id" => foreign.id, "filename" => "private.pdf" },
          { "material_id" => @material.id, "filename" => "notes.pdf" }
        ],
        { "notes.pdf" => @material.id }
      ],
      "missing material id" => [
        [
          { "material_id" => 0, "filename" => "gone.pdf" },
          { "material_id" => @material.id, "filename" => "notes.pdf" }
        ],
        { "notes.pdf" => @material.id }
      ],
      "duplicate filename where one material is missing" => [
        [
          { "material_id" => @material.id, "filename" => "notes.pdf" },
          { "material_id" => 0, "filename" => "notes.pdf" }
        ],
        { "notes.pdf" => @material.id }
      ],
      "everything combined" => [
        [
          { "material_id" => @material.id, "filename" => "notes.pdf" },
          { "material_id" => duplicate.id, "filename" => "notes.pdf" },
          { "material_id" => foreign.id, "filename" => "private.pdf" },
          { "material_id" => 0, "filename" => "gone.pdf" },
          { "material_id" => @other_material.id, "filename" => "" },
          { "material_id" => @other_material.id, "filename" => "forces.pdf" }
        ],
        { "forces.pdf" => @other_material.id }
      ],
      "empty" => [ [], {} ]
    }

    scenarios.each do |name, (references, expected_ids)|
      old_ids = SourceCitations.lookup(@course, references).transform_values(&:id)
      new_ids = SourceCitations.lookup_ids(@course, references)

      assert_equal expected_ids, old_ids, "full lookup regressed for #{name}"
      assert_equal old_ids, new_ids, "ids differ for #{name}"
      assert_equal ActiveSupport::Cache.expand_cache_key([ old_ids ]),
        ActiveSupport::Cache.expand_cache_key([ new_ids ]),
        "expanded cache key differs for #{name}"
      # Reference order must not change the key: the shared builder sorts by
      # filename because expand_cache_key itself joins hashes in insertion order.
      assert_equal ActiveSupport::Cache.expand_cache_key([ new_ids ]),
        ActiveSupport::Cache.expand_cache_key([ SourceCitations.lookup_ids(@course, references.reverse) ]),
        "cache key is order-sensitive for #{name}"
    end
  end

  test "a lesson's narrow ids equal its full citation references" do
    lesson = build_lesson([
      { "material_id" => @material.id, "filename" => "notes.pdf" },
      { "material_id" => @other_material.id, "filename" => "forces.pdf" }
    ])

    assert_equal lesson.citation_references.transform_values(&:id), lesson.citation_reference_ids
  end

  test "narrow resolution runs one materials query and no attachment or blob queries" do
    references = [ { "material_id" => @material.id, "filename" => "notes.pdf" } ]

    result, queries = capture_queries(/FROM "materials"|FROM "active_storage_/) do
      SourceCitations.lookup_ids(@course, references)
    end

    assert_equal({ "notes.pdf" => @material.id }, result)
    assert_equal 1, queries.count { |sql| sql.match?(/FROM "materials"/) }
    assert_equal 1, queries.size
  end

  test "a cache-hit lesson open runs one narrow materials query where the full load ran three" do
    lesson = build_lesson([{ "material_id" => @material.id, "filename" => "notes.pdf" }])
    store = ActiveSupport::Cache::MemoryStore.new

    Rails.stub(:cache, store) do
      miss_html = lesson_reader_html(lesson.document, lesson: lesson)
      assert_includes miss_html, "notes.pdf"

      fresh = Lesson.find(lesson.id)
      hit_html, queries = capture_queries(/FROM "materials"|FROM "active_storage_/) do
        lesson_reader_html(fresh.document, lesson: fresh)
      end

      assert_equal miss_html, hit_html
      assert_equal 1, queries.count { |sql| sql.match?(/FROM "materials"/) }, queries.inspect
      assert_empty queries.select { |sql| sql.match?(/active_storage_/) }, queries.inspect
    end
  end

  test "a cache miss runs the narrow query plus the full materials load" do
    lesson = build_lesson([{ "material_id" => @material.id, "filename" => "notes.pdf" }])
    store = ActiveSupport::Cache::MemoryStore.new

    Rails.stub(:cache, store) do
      _, queries = capture_queries(/FROM "materials"|FROM "active_storage_/) do
        lesson_reader_html(lesson.document, lesson: lesson)
      end

      # Narrow pluck + full lookup (materials, attachments, blobs preloads).
      assert_equal 2, queries.count { |sql| sql.match?(/FROM "materials"/) }, queries.inspect
      assert_equal 1, queries.count { |sql| sql.match?(/active_storage_attachments/) }, queries.inspect
      assert_equal 1, queries.count { |sql| sql.match?(/active_storage_blobs/) }, queries.inspect
    end
  end

  test "body and reference sheet in one request share the memoized narrow resolution" do
    lesson = build_lesson([{ "material_id" => @material.id, "filename" => "notes.pdf" }])
    store = ActiveSupport::Cache::MemoryStore.new

    Rails.stub(:cache, store) do
      # Warm both cache keys so neither helper call below can hide behind a miss.
      lesson_reader_html(lesson.document, lesson: lesson)
      lesson_reader_html(lesson.reference_document, lesson: lesson, anchor_prefix: "reference-section-")

      fresh = Lesson.find(lesson.id)
      _, queries = capture_queries(/FROM "materials"|FROM "active_storage_/) do
        lesson_reader_html(fresh.document, lesson: fresh)
        lesson_reader_html(fresh.reference_document, lesson: fresh, anchor_prefix: "reference-section-")
      end

      # One narrow query total: the reference sheet reuses the memoized ids
      # instead of re-resolving, and neither hit loads the materials.
      assert_equal 1, queries.count { |sql| sql.match?(/FROM "materials"/) }, queries.inspect
      assert_equal 1, queries.size, queries.inspect
    end
  end

  test "a lesson with no source references runs no materials queries on the reader path" do
    lesson = build_lesson([])
    store = ActiveSupport::Cache::MemoryStore.new

    ids, queries = capture_queries(/FROM "materials"|FROM "active_storage_/) { lesson.citation_reference_ids }
    assert_empty ids
    assert_empty queries

    Rails.stub(:cache, store) do
      _, queries = capture_queries(/FROM "materials"|FROM "active_storage_/) do
        lesson_reader_html(lesson.document, lesson: lesson)
        lesson_reader_html(lesson.reference_document, lesson: lesson, anchor_prefix: "reference-section-")
      end
      assert_empty queries
    end
  end

  test "the full references stay memoized after a cache miss for the sources partial" do
    lesson = build_lesson([{ "material_id" => @material.id, "filename" => "notes.pdf" }])
    store = ActiveSupport::Cache::MemoryStore.new

    Rails.stub(:cache, store) do
      lesson_reader_html(lesson.document, lesson: lesson)

      references, queries = capture_queries(/FROM "materials"|FROM "active_storage_/) { lesson.citation_references }
      assert_equal({ "notes.pdf" => @material }, references)
      assert_empty queries
    end
  end

  private
    def build_lesson(references)
      lesson = create_ready_lesson(
        @course,
        html: "<article><h1>Topic</h1><section><h2>Idea</h2><p>See notes.pdf and forces.pdf.</p></section></article>"
      )
      lesson.update!(source_references: references)
      lesson
    end

    def capture_queries(pattern)
      queries = []
      subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
        queries << payload[:sql] if payload[:sql].match?(pattern) && payload[:name] != "SCHEMA"
      end
      result = yield
      [ result, queries ]
    ensure
      ActiveSupport::Notifications.unsubscribe(subscriber)
    end
end
