require "test_helper"

class AiRateLimitsTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as users(:ada)
    @course = courses(:physics)
    @path = @course.learning_path || @course.create_learning_path!
    @path.update!(status: :ready, source_notes: "notes.txt")
    session = @path.study_sessions.create!(topic: "Forces", position: 0, minutes: 15)
    @lesson = session.create_lesson!(status: :ready, title: session.topic)
    revision = @lesson.lesson_revisions.create!(
      html: "<article><h1>Forces</h1><section><h2>Push and pull</h2><p>A force changes motion.</p></section></article>",
      exercises: [ { "question" => "What is a force?", "answer" => "A push or a pull." } ]
    )
    @lesson.update!(current_revision: revision)
  end

  test "Nova requests are rate limited per user" do
    with_rate_limit_cache do
      10.times do |index|
        post lesson_nova_messages_path(@lesson), params: { nova_message: { request_text: "Question #{index}", section_index: 0 } }
      end
      assert_response :redirect

      post lesson_nova_messages_path(@lesson), params: { nova_message: { request_text: "One more", section_index: 0 } }
    end

    assert_response :too_many_requests
  end

  test "practice submissions are rate limited per user" do
    with_rate_limit_cache do
      10.times do |index|
        post lesson_attempts_path(@lesson), params: {
          attempt: { exercise_index: 0, response_text: "A push or a pull", submission_token: "practice-#{index}" }
        }
        assert_response :redirect
      end

      post lesson_attempts_path(@lesson), params: {
        attempt: { exercise_index: 0, response_text: "One more", submission_token: "practice-final" }
      }
    end

    assert_response :too_many_requests
  end

  test "study path changes are rate limited per user" do
    with_rate_limit_cache do
      5.times { post course_learning_path_path(@course) }
      assert_response :redirect

      post course_learning_path_path(@course)
    end

    assert_response :too_many_requests
  end
end
