require "test_helper"

class SourceCitationsTest < ActiveSupport::TestCase
  setup do
    @course = courses(:physics)
    @material = create_material(@course, filename: "notes.pdf", status: :ready)
  end

  test "maps the filenames a document recorded to the materials they came from" do
    references = [ { "material_id" => @material.id, "filename" => "notes.pdf" } ]

    assert_equal({ "notes.pdf" => @material }, SourceCitations.lookup(@course, references))
  end

  test "leaves a filename two materials share out of the links" do
    duplicate = create_material(@course, filename: "notes.pdf", status: :ready)
    references = [
      { "material_id" => @material.id, "filename" => "notes.pdf" },
      { "material_id" => duplicate.id, "filename" => "notes.pdf" }
    ]

    assert_empty SourceCitations.lookup(@course, references)
  end

  test "drops references to materials that are gone or belong to another course" do
    other = create_material(courses(:compilers), filename: "private.pdf", status: :ready)
    references = [
      { "material_id" => other.id, "filename" => "private.pdf" },
      { "material_id" => 0, "filename" => "gone.pdf" }
    ]

    assert_empty SourceCitations.lookup(@course, references)
  end

  test "a lesson keeps the references it was generated with when the path changes" do
    path = @course.create_learning_path!(status: :ready, milestones: [ { "title" => "Forces" } ])
    session = path.study_sessions.create!(position: 0, topic: "Forces", minutes: 15)
    lesson = session.create_lesson!(title: "Forces")
    lesson.update!(source_references: [ { "material_id" => @material.id, "filename" => "notes.pdf" } ])
    path.update!(material_ids: [])

    assert_equal({ "notes.pdf" => @material }, lesson.citation_references)
  end

  test "a summary cites the materials it recorded, not a later upload" do
    summary = summaries(:physics_summary)
    summary.update!(source_material_ids: [ @material.id ])
    create_material(@course, filename: "later.pdf", status: :ready)

    assert_equal({ "notes.pdf" => @material }, summary.citation_references)
  end

  test "lookup uses materials the caller already loaded instead of reloading them" do
    references = [ { "material_id" => @material.id, "filename" => "notes.pdf" } ]

    result, material_queries = capture_queries(/FROM "materials"/) do
      SourceCitations.lookup(@course, references, materials: [ @material ])
    end

    assert_equal({ "notes.pdf" => @material }, result)
    assert_empty material_queries

    duplicate = create_material(@course, filename: "notes.pdf", status: :ready)
    ambiguous = [
      { "material_id" => @material.id, "filename" => "notes.pdf" },
      { "material_id" => duplicate.id, "filename" => "notes.pdf" }
    ]
    assert_empty SourceCitations.lookup(@course, ambiguous, materials: [ @material, duplicate ])
  end

  test "a summary does not reload the materials it already loaded for its citations" do
    summary = summaries(:physics_summary)
    summary.update!(source_material_ids: [ @material.id ])

    references, material_queries = capture_queries(/FROM "materials"/) { summary.citation_references }

    assert_equal({ "notes.pdf" => @material }, references)
    # Only the summary's own preloaded load. The lookup used to reload the same
    # rows bare, and the helper then lazy-loaded each attachment and blob.
    assert_equal 1, material_queries.size

    _, attachment_queries = capture_queries(/active_storage_(attachments|blobs)/) do
      references.each_value { |material| material.pdf? }
    end
    assert_empty attachment_queries
  end

  test "a summary memoizes its citation references across calls" do
    summary = summaries(:physics_summary)
    summary.update!(source_material_ids: [ @material.id ])

    references, material_queries = capture_queries(/FROM "materials"/) do
      first = summary.citation_references
      assert_same first, summary.citation_references
      first
    end

    assert_equal({ "notes.pdf" => @material }, references)
    assert_equal 1, material_queries.size
  end

  test "a summary with no recorded materials cites the course's ready materials without a separate ids query" do
    summary = summaries(:physics_summary)
    summary.update!(source_material_ids: [], extra_request: "")
    create_material(@course, filename: "pending.pdf", status: :pending)
    create_material(courses(:compilers), filename: "other.pdf", status: :ready)

    references, material_queries = capture_queries(/FROM "materials"/) do
      first = summary.citation_references
      assert_same first, summary.citation_references
      first
    end

    assert_equal @material, references["notes.pdf"]
    assert_includes references.keys, "notes.txt"
    assert_not_includes references.keys, "pending.pdf"
    assert_not_includes references.keys, "other.pdf"
    # One materials load for both calls: the ready ids ride along as a subquery.
    assert_equal 1, material_queries.size
    assert_empty material_queries.select { |sql| sql.match?(/\ASELECT "materials"\."id" FROM/) }
  end

  test "a topic-only summary cites no materials" do
    summary = summaries(:physics_summary)
    summary.update!(source_material_ids: [], extra_request: "Motion")

    assert_empty summary.citation_references
  end

  test "a lesson lookup preloads the file blob the citation helper reads" do
    path = @course.create_learning_path!(status: :ready, milestones: [ { "title" => "Forces" } ])
    session = path.study_sessions.create!(position: 0, topic: "Forces", minutes: 15)
    lesson = session.create_lesson!(title: "Forces")
    lesson.update!(source_references: [ { "material_id" => @material.id, "filename" => "notes.pdf" } ])

    references = lesson.citation_references

    _, attachment_queries = capture_queries(/active_storage_(attachments|blobs)/) do
      references.each_value { |material| material.pdf? }
    end
    assert_empty attachment_queries
  end

  private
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
