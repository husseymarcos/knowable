require "test_helper"
require "action_cable"
require "turbo/broadcastable/test_helper"

class NovaMessageTest < ActiveSupport::TestCase
  include Turbo::Broadcastable::TestHelper
  setup do
    path = courses(:physics).create_learning_path!(status: :ready)
    session = path.study_sessions.create!(topic: "Forces", position: 0, minutes: 15)
    @lesson = session.create_lesson!(title: "Forces", status: :ready)
    @revision = @lesson.lesson_revisions.create!(html: "<article><h1>Forces</h1><section><h2>Interactions</h2><p>Identify each force.</p></section></article>", exercises: [{ "question" => "Which force?", "answer" => "Gravity." }])
    @lesson.update!(current_revision: @revision)
    @message = @lesson.nova_messages.create!(base_revision: @revision, request_text: "Explain better", section_index: 0)
  end

  test "a revised part is broadcast with its source links, in place of only that part" do
    material = create_material(courses(:physics), filename: "notes.pdf")
    @revision.update!(html: "<article><h1>Forces</h1><section><h2>Interactions</h2><p>Identify each force.</p></section><section><h2>Diagrams</h2><p>Draw them.</p></section></article>")
    @lesson.study_session.learning_path.update!(material_ids: [ material.id ])
    @message.update!(section_index: 1)
    result = { "action" => "revise", "answer" => "Changed", "section_html" => "<section><h2>Diagrams</h2><p>Draw each arrow, as in notes.pdf, p. 2.</p></section>" }

    broadcasts = Ai::Teaching.stub(:nova, result) { capture_turbo_stream_broadcasts([ @lesson, :nova ]) { @message.generate! } }

    part = broadcasts.find { |stream| stream["target"] == "lesson-part-1" }
    assert_not_nil part, broadcasts.map { |stream| stream["target"] }.inspect
    assert_includes part.to_html, "Draw each arrow"
    assert_not_includes part.to_html, "Identify each force"
    assert_includes part.to_html, 'id="lesson-part-1"'
  end

  test "an invalid document revision cannot publish lesson history" do
    Ai::Teaching.stub(:nova, { "action" => "revise", "answer" => "Changed", "section_html" => "<section><h2>Different topic</h2><p>Changed.</p></section>" }) do
      assert_no_difference "LessonRevision.count" do
        assert_raises(StudyDocument::InvalidContent) { @message.generate! }
      end
    end
    assert_equal @revision, @lesson.reload.current_revision
    assert @message.reload.error?
  end

  test "a stale revision cannot replace a newer lesson" do
    newer = @lesson.lesson_revisions.create!(previous_revision: @revision, html: @revision.html, exercises: @revision.exercises)
    @lesson.update!(current_revision: newer)
    Ai::Teaching.stub(:nova, { "action" => "revise", "answer" => "Changed", "section_html" => "<section><h2>Interactions</h2><p>Changed.</p></section>" }) do
      assert_no_difference "LessonRevision.count" do
        error = assert_raises(RuntimeError) { @message.generate! }
        assert_match /changed while Nova was working/, error.message
      end
    end
    assert_equal newer, @lesson.reload.current_revision
    assert @message.reload.error?
  end

  test "the lesson edit rolls back if its Nova answer cannot publish" do
    result = { "action" => "revise", "answer" => "Changed", "section_html" => "<section><h2>Interactions</h2><p>Changed.</p></section>" }
    Ai::Teaching.stub(:nova, result) do
      @message.stub(:update!, ->(*) { raise "Answer could not be saved" }) do
        assert_no_difference "LessonRevision.count" do
          assert_raises(RuntimeError) { @message.generate! }
        end
      end
    end
    assert_equal @revision, @lesson.reload.current_revision
    assert @message.reload.error?
    assert_nil @message.answer
  end

  test "a finished answer is broadcast to the lesson conversation" do
    assert_turbo_stream_broadcasts [ @lesson, :nova ] do
      Ai::Teaching.stub(:nova, { "action" => "answer", "answer" => "A net force changes motion." }) do
        @message.generate!
      end
    end

    assert_equal "A net force changes motion.", @message.reload.answer
  end

  test "a failed answer is broadcast so the working placeholder does not hang" do
    assert_turbo_stream_broadcasts [ @lesson, :nova ] do
      Ai::Teaching.stub(:nova, ->(*) { raise Generatable::UserError, "Nova could not answer." }) do
        assert_raises(Generatable::UserError) { @message.generate! }
      end
    end

    assert @message.reload.error?
  end

  test "a revised section is broadcast with the reader" do
    result = { "action" => "revise", "answer" => "Added an example.", "section_html" => "<section><h2>Interactions</h2><p>Identify each force.</p><p>A second example.</p></section>" }
    assert_turbo_stream_broadcasts [ @lesson, :nova ], count: 2 do
      Ai::Teaching.stub(:nova, result) { @message.generate! }
    end

    assert_equal "Added an example.", @message.reload.answer
    assert_includes @lesson.reload.document.html, "A second example."
  end
end
