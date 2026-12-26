require "test_helper"

class DismissalsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:ada)
    @course = courses(:physics)
    travel_to Time.utc(2026, 10, 6, 12)
    sign_in_as @user
  end

  test "cannot dismiss another student's course or an unknown kind" do
    post dismissal_path, params: { course_id: courses(:compilers).id, kind: "add_class_times" }, as: :turbo_stream
    assert_response :not_found

    post dismissal_path, params: { course_id: @course.id, kind: "get_ahead" }, as: :turbo_stream
    assert_response :bad_request

    assert_not Dismissal.exists?
  end
end
