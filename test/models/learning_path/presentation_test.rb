require "test_helper"

class LearningPath::PresentationTest < ActiveSupport::TestCase
  setup do
    @path = courses(:physics).create_learning_path!(status: :ready, milestones: [{ "title" => "Forces", "minutes" => 15 }])
    @session = @path.study_sessions.create!(topic: "Forces", position: 0, minutes: 15)
  end

  test "exhausted map work can retry once without regenerating lessons" do
    session_ids = @path.study_sessions.ids
    calls = 0
    Ai::Teaching.stub(:presentation, ->(**) { calls += 1; raise "Provider unavailable" }) do
      perform_enqueued_jobs(only: GenerateStudyPathPresentationJob) do
        GenerateStudyPathPresentationJob.perform_later(@path, @path.milestones)
      end
    end
    assert_equal 3, calls
    assert @path.reload.ready?
    assert_equal LearningPath::Presentation::FAILURE_MESSAGE, @path.error_message
    assert_nil @path.presentation_html

    assert_enqueued_with(job: GenerateStudyPathPresentationJob, args: [@path, @path.milestones]) do
      assert @path.retry_later
    end
    assert_no_enqueued_jobs do
      assert_not @path.retry_later
    end
    @path.presentation.generate!
    assert @path.reload.presentation_html.present?
    assert_nil @path.error_message
    assert_equal session_ids, @path.study_sessions.ids
    assert @path.study_sessions.exists?(@session.id)
  end

  test "a failed old map cannot mark updated coursework as failed" do
    old_milestones = @path.milestones
    @path.update!(milestones: old_milestones + [{ "title" => "Motion", "minutes" => 15 }])

    @path.presentation.failed!(old_milestones)

    assert_nil @path.reload.error_message
    assert @path.ready?
  end

  test "saved maps cannot be redrawn or marked failed by duplicate work" do
    @path.presentation.generate!
    saved = @path.reload.presentation_html
    Ai::Teaching.stub(:presentation, ->(**) { flunk "A saved map must not be regenerated" }) do
      @path.presentation.generate!
    end
    @path.presentation.failed!(@path.milestones)
    assert_no_enqueued_jobs do
      assert_not @path.retry_later
    end
    assert_equal saved, @path.reload.presentation_html
    assert_nil @path.error_message
  end

  test "a concurrent map publication wins over an in-flight result" do
    saved = "<article><h1>Saved map</h1><div data-session-position=\"0\">Forces</div></article>"
    result = { "html" => "<article><h1>Later map</h1><div data-session-position=\"0\">Forces</div></article>" }
    Ai::Teaching.stub(:presentation, ->(**) { LearningPath.find(@path.id).update!(presentation_html: saved); result }) do
      @path.presentation.generate!
    end
    assert_equal saved, @path.reload.presentation_html
  end

  test "milestone changes invalidate and enqueue a map of the committed selection" do
    @path.presentation.generate!
    @path.update!(error_message: "An old error")
    milestones = @path.milestones + [{ "title" => "Motion", "minutes" => 15 }]

    assert_enqueued_with(job: GenerateStudyPathPresentationJob, args: [@path, milestones]) do
      @path.update!(milestones: milestones)
    end
    assert_nil @path.reload.presentation_html
    assert_nil @path.error_message
  end
end
