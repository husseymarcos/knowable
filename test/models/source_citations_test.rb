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
end
