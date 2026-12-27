require "test_helper"

class LessonsControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as users(:ada)
    path = courses(:physics).learning_path || courses(:physics).create_learning_path!
    path.update!(status: :ready, source_notes: "notes.txt")
    session = path.study_sessions.create!(topic: "Identify forces", position: 0, minutes: 15)
    @lesson = session.create_lesson!(status: :generating, title: session.topic)
    @frame_id = ActionView::RecordIdentifier.dom_id(@lesson)
    @frame_headers = { "Turbo-Frame" => @frame_id }
  end

  test "a frame refresh of a generating lesson renders the generating frame without building the study path" do
    StudyPath.stub(:new, ->(*) { flunk "StudyPath must not be built for a lesson frame refresh" }) do
      get lesson_path(@lesson), headers: @frame_headers
    end

    assert_response :success
    assert_select "turbo-frame##{@frame_id} .lesson-generation" do
      assert_select "h1", @lesson.title
    end
  end

  test "a lesson frame loads the learning path by id and course_id only, without source_notes" do
    sqls = []
    callback = ->(_name, _start, _finish, _id, payload) { sqls << payload[:sql].to_s if payload[:sql].to_s.include?("learning_paths") }
    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") do
      get lesson_path(@lesson), headers: @frame_headers
    end

    assert_response :success
    assert sqls.any? { |sql| sql.include?(%(SELECT "learning_paths"."id", "learning_paths"."course_id")) }, "expected a narrow learning_paths select: #{sqls.inspect}"
    assert sqls.none? { |sql| sql.include?("source_notes") }, "must not load the source_notes payload: #{sqls.inspect}"
  end

  test "a full lesson request still builds the study path" do
    assert get_with_path_tracking(lesson_path(@lesson))
    assert_response :success
    assert_select "turbo-frame##{@frame_id} .lesson-generation"
  end

  test "a frame refresh for another frame still builds the study path" do
    assert get_with_path_tracking(lesson_path(@lesson), headers: { "Turbo-Frame" => "some_other_frame" })
    assert_response :success
    assert_select "turbo-frame##{@frame_id} .lesson-generation"
  end

  test "a full lesson request reuses the study path sessions for its neighbours" do
    prev_lesson, next_lesson = neighbouring_lessons
    sqls = capture_session_sqls { get lesson_path(@lesson) }

    assert_response :success
    assert_select "a.lesson-previous[href=?]", lesson_path(prev_lesson)
    assert_select "a.lesson-next[href=?]", lesson_path(next_lesson)
    # Only the session lookup and the study path's own load remain: the
    # pluck-and-reload neighbours used to add has no work left to do.
    assert_equal 2, sqls.size, "expected no extra study_sessions loads: #{sqls.inspect}"
    assert sqls.none? { |sql| sql.include?(%(SELECT "study_sessions"."scheduled_on", "study_sessions"."position")) }, "neighbours must not pluck the path sessions again: #{sqls.inspect}"
  end

  test "a lesson frame refresh still loads neighbours directly without building the study path" do
    neighbouring_lessons
    sqls = nil
    StudyPath.stub(:new, ->(*) { flunk "StudyPath must not be built for a lesson frame refresh" }) do
      sqls = capture_session_sqls { get lesson_path(@lesson), headers: @frame_headers }
    end

    assert_response :success
    assert sqls.any? { |sql| sql.include?(%(SELECT "study_sessions"."scheduled_on", "study_sessions"."position")) }, "frame refresh must keep the direct neighbours load: #{sqls.inspect}"
  end

  private
    def neighbouring_lessons
      path = LearningPath.find(@lesson.study_session.learning_path_id)
      prev_session = path.study_sessions.create!(topic: "Before", position: 0, minutes: 15)
      prev_lesson = prev_session.create_lesson!(status: :generating, title: "Before")
      next_session = path.study_sessions.create!(topic: "After", position: 2, minutes: 15)
      next_lesson = next_session.create_lesson!(status: :generating, title: "After")
      today = Date.current
      prev_session.update_columns(scheduled_on: today, position: 0)
      @lesson.study_session.update_columns(scheduled_on: today, position: 1)
      next_session.update_columns(scheduled_on: today, position: 2)
      [ prev_lesson, next_lesson ]
    end

    def capture_session_sqls
      sqls = []
      callback = ->(_name, _start, _finish, _id, payload) { sqls << payload[:sql].to_s if payload[:sql].to_s.include?(%(FROM "study_sessions")) }
      ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { yield }
      sqls.select { |sql| sql.start_with?("SELECT") }
    end
    def get_with_path_tracking(path, headers: {})
      built = false
      original_new = StudyPath.method(:new)
      tracking = ->(*args, **kwargs) { built = true; original_new.call(*args, **kwargs) }
      StudyPath.stub(:new, tracking) { get path, headers: headers }
      built
    end
end
