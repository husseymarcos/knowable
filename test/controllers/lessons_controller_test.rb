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

  private
    def get_with_path_tracking(path, headers: {})
      built = false
      original_new = StudyPath.method(:new)
      tracking = ->(*args, **kwargs) { built = true; original_new.call(*args, **kwargs) }
      StudyPath.stub(:new, tracking) { get path, headers: headers }
      built
    end
end
