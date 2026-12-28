require "test_helper"

class SourceCitationsTest < ActiveSupport::TestCase
  setup do
    @course = courses(:physics)
    @material = create_material(@course, filename: "notes.pdf", status: :ready)
  end

  test "maps the filenames a document recorded to the materials they came from" do
    references = [ { "material_id" => @material.id, "filename" => "notes.pdf" } ]

    assert_equal({ "notes.pdf" => @material }, SourceCitations.resolve(@course, references).references)
  end

  test "leaves a filename two materials share out of the links" do
    duplicate = create_material(@course, filename: "notes.pdf", status: :ready)
    references = [
      { "material_id" => @material.id, "filename" => "notes.pdf" },
      { "material_id" => duplicate.id, "filename" => "notes.pdf" }
    ]

    assert_empty SourceCitations.resolve(@course, references).references
  end

  test "drops references to materials that are gone or belong to another course" do
    other = create_material(courses(:compilers), filename: "private.pdf", status: :ready)
    references = [
      { "material_id" => other.id, "filename" => "private.pdf" },
      { "material_id" => 0, "filename" => "gone.pdf" }
    ]

    assert_empty SourceCitations.resolve(@course, references).references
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

  test "resolve uses materials the caller already loaded instead of reloading them" do
    references = [ { "material_id" => @material.id, "filename" => "notes.pdf" } ]

    result, material_queries = capture_queries(/FROM "materials"/) do
      SourceCitations.resolve(@course, references, materials: [ @material ]).references
    end

    assert_equal({ "notes.pdf" => @material }, result)
    assert_empty material_queries

    duplicate = create_material(@course, filename: "notes.pdf", status: :ready)
    ambiguous = [
      { "material_id" => @material.id, "filename" => "notes.pdf" },
      { "material_id" => duplicate.id, "filename" => "notes.pdf" }
    ]
    assert_empty SourceCitations.resolve(@course, ambiguous, materials: [ @material, duplicate ]).references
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

  test "a lesson resolution preloads the file blob the citation linker reads" do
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

  test "link_html rewrites cited filenames through the URL builder without ActionView" do
    references = { "notes.pdf" => @material }
    html = "<article><p>See notes.pdf, page 3 and notes.pdf again; also <code>notes.pdf</code> and <a href=https://x.test>notes.pdf</a>.</p></article>"

    linked = SourceCitations.link_html(html, references: references) do |material, page:|
      "/materials/#{material.id}#{page ? "?page=#{page}" : ""}"
    end
    fragment = Nokogiri::HTML5.fragment(linked)

    links = fragment.css("a").select { |link| link["href"].start_with?("/materials/") }
    assert_equal 2, links.size, "code contents stay unlinked"
    assert_equal "https://x.test", fragment.at_css("a[href='https://x.test']")["href"], "existing anchors stay untouched"
    assert_equal "/materials/#{@material.id}?page=3", links.first["href"]
    assert_equal "Notes, page 3", links.first.text
    assert_equal "notes.pdf", links.first["title"]
    assert_equal "/materials/#{@material.id}", links.second["href"]
  end

  test "link_html leaves text alone without references or when the builder declines" do
    html = "<p>See notes.pdf.</p>"

    assert_equal html, SourceCitations.link_html(html, references: {})
    assert_equal html, SourceCitations.link_html(html, references: { "notes.pdf" => @material }) { nil }
  end

  test "reference_ids matches the resolved references with one ids-only query" do
    references = [ { "material_id" => @material.id, "filename" => "notes.pdf" } ]
    resolution = SourceCitations.resolve(@course, references)

    ids, queries = capture_queries(/FROM "materials"|FROM "active_storage_/) { resolution.reference_ids }

    assert_equal({ "notes.pdf" => @material.id }, ids)
    assert_equal 1, queries.size
    assert_equal ids, resolution.references.transform_values(&:id)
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
