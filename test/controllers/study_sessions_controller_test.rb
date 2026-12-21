require "test_helper"

class StudySessionsControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as users(:ada)
    @path = courses(:physics).create_learning_path!(status: :ready)
  end

  test "starting a session that is still generating lands on the branded background card" do
    session = @path.study_sessions.create!(position: 0, topic: "Identify forces", minutes: 15)

    assert_difference "Lesson.count", 1 do
      post start_study_session_path(session)
    end

    lesson = session.reload.lesson
    assert_redirected_to lesson_path(lesson)

    get lesson_path(lesson)
    assert_response :success
    assert_select "#lesson-generating-#{lesson.id}" do
      assert_select "img[src*='nova/reading']"
      assert_select ".lesson-generation-course", text: /Physics/
      assert_select "h1", text: "Identify forces"
      assert_select "[role='progressbar']"
      assert_select "a[href=?]", home_path, text: /Don’t wait/
    end
    assert_select "[data-controller='refresh-frame']", count: 0
  end

  test "starting a ready lesson goes straight to the reader" do
    session = @path.study_sessions.create!(position: 0, topic: "Identify forces", minutes: 15)
    lesson = session.prepare_lesson!
    lesson.update!(status: :ready)

    post start_study_session_path(session)

    assert_redirected_to lesson_path(lesson)
  end
end
