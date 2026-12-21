require "test_helper"

class Lesson::RevisionsTest < ActiveSupport::TestCase
  setup do
    path = courses(:physics).create_learning_path!(status: :ready)
    session = path.study_sessions.create!(topic: "Forces", position: 0, minutes: 15)
    @lesson = session.create_lesson!(title: "Forces", status: :ready)
    @original = @lesson.lesson_revisions.create!(
      html: "<article><h1>Forces</h1><section><h2>Interactions</h2><p>Identify each force.</p></section><section><h2>Motion</h2><p>Keep this explanation.</p></section></article>",
      exercises: [{ "question" => "Which force?", "answer" => "Gravity." }])
    @lesson.update!(current_revision: @original)
  end

  test "editing and undo preserve the original exercise context and other sections" do
    reveal = @lesson.exercise_reveals.create!(exercise_digest: ExerciseReveal.digest(@original.exercises.first))
    attempt = @lesson.attempts.create!(lesson_revision: @original, exercise_index: 0, response_text: "Gravity", submission_token: SecureRandom.uuid)

    revision = revise
    assert_equal revision, @lesson.reload.current_revision
    assert_equal @original, revision.previous_revision
    assert_equal @original.exercises, revision.exercises
    assert_includes revision.html, "A second example."
    assert_includes revision.html, "Keep this explanation."
    assert_equal @original, attempt.reload.lesson_revision
    assert_equal reveal.exercise_digest, ExerciseReveal.digest(revision.exercises.first)

    @lesson.undo!
    assert_equal @original, @lesson.reload.current_revision
    @lesson.undo!
    assert_equal @original, @lesson.reload.current_revision
    assert_equal 2, @lesson.lesson_revisions.count
  end

  test "the parsed document follows edits undo and reload on the same lesson instance" do
    original = @lesson.document
    assert_same original, @lesson.document

    revise
    assert_includes @lesson.document.section_html(0), "A second example."
    assert_not_same original, @lesson.document

    @lesson.undo!
    assert_equal original.html, @lesson.document.html

    Lesson.find(@lesson.id).revise_section!(base_revision: @original, section_index: 0, html: edited_section, reason: "Another editor")
    assert_equal original.html, @lesson.document.html
    assert_includes @lesson.reload.document.section_html(0), "A second example."
  end

  test "changing revision HTML in place invalidates the document and still validates content" do
    original = @lesson.document
    @lesson.current_revision.html.sub!("Identify each force.", "Identify gravity.")
    assert_includes @lesson.document.section_html(0), "Identify gravity."
    assert_not_same original, @lesson.document

    @lesson.current_revision.html.replace("<article>")
    assert_raises(StudyDocument::InvalidContent) { @lesson.document }
    assert_raises(StudyDocument::InvalidContent) { @lesson.document }
  end

  test "an old Lesson instance cannot publish an edit after another editor" do
    old_lesson = Lesson.find(@lesson.id)
    old_lesson.current_revision
    current = revise

    assert_no_difference "LessonRevision.count" do
      assert_raises(RuntimeError) do
        old_lesson.revise_section!(base_revision: @original, section_index: 0, html: edited_section, reason: "Late edit")
      end
    end
    assert_equal current, @lesson.reload.current_revision
  end

  test "invalid edits leave the current revision and history unchanged" do
    assert_no_difference "LessonRevision.count" do
      assert_raises(StudyDocument::InvalidContent) do
        @lesson.revise_section!(base_revision: @original, section_index: 0, html: "<section><h2>Other topic</h2><p>Changed.</p></section>", reason: "Edit")
      end
    end
    assert_equal @original, @lesson.reload.current_revision
  end

  test "editing after undo branches from the restored revision" do
    abandoned = revise
    @lesson.undo!
    replacement = revise

    assert_equal @original, replacement.previous_revision
    assert_not_equal abandoned, replacement
    assert_equal replacement, @lesson.reload.current_revision
    assert @lesson.lesson_revisions.exists?(abandoned.id)
  end

  test "generate! logs structured phase timings and token counts" do
    path = courses(:physics).learning_path
    path.update!(source_notes: "Notes")
    session = path.study_sessions.create!(topic: "Kinematics", position: 1, minutes: 15)
    lesson = session.create_lesson!(title: "Kinematics")

    adapter = Class.new(Ai::Client::FakeAdapter) do
      def chat(**args)
        ActiveSupport::Notifications.instrument("chat.ai_client", model: args[:model]) do |payload|
          payload[:input_tokens] = 900
          payload[:output_tokens] = 320
          super
        end
      end
    end.new

    output = StringIO.new
    logger = ActiveSupport::Logger.new(output)
    Rails.stub(:logger, logger) do
      Ai::Client.with_adapter(adapter) { lesson.generate! }
    end

    line = output.string.lines.find { |entry| entry.include?("Lesson#generate!") }
    assert line.present?, "Expected structured Lesson#generate! timing log"
    assert_includes line, "lesson_id=#{lesson.id}"
    assert_includes line, "queue_wait_ms="
    assert_includes line, "context_ms="
    assert_includes line, "llm_ms="
    assert_includes line, "validate_ms="
    assert_includes line, "publish_ms="
    assert_includes line, "total_ms="
    assert_includes line, "input_tokens=900"
    assert_includes line, "output_tokens=320"
  end

  private
    def edited_section = "<section><h2>Interactions</h2><p>A second example.</p></section>"

    def revise
      @lesson.revise_section!(base_revision: @original, section_index: 0, html: edited_section, reason: "Another example")
    end
end
