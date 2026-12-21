require "test_helper"

class DismissalsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:ada)
    @course = courses(:physics)
    travel_to Time.utc(2026, 10, 6, 12)
    sign_in_as @user
  end

  test "Not now hides a setup row for a week, and hiding the last row hides the card" do
    post dismissal_path, params: { course_id: @course.id, kind: "add_class_times" }, as: :turbo_stream

    assert_response :success
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    assert_includes response.body, 'target="next-actions"'
    assert_equal [ [ @course.id, "add_class_times", Date.new(2026, 10, 13) ] ],
      @user.dismissals.pluck(:course_id, :kind, :resumes_on)

    get home_path
    assert_select "#next-actions", count: 0
    assert_select ".next-class-reminder a[href=?]", course_path(@course, tab: "details"), count: 0
    assert_select ".next-class-reminder", text: /No upcoming class/

    delete dismissal_path, as: :turbo_stream

    assert_response :success
    assert_empty @user.dismissals
    get home_path
    assert_select ".desk-todo a[href=?]", course_path(@course, tab: "details"), text: "Add"
    assert_select ".next-class-reminder a[href=?]", course_path(@course, tab: "details"), text: "Add class times"
  end

  test "a dismissal expires after a week" do
    post dismissal_path, params: { course_id: @course.id, kind: "add_class_times" }, as: :turbo_stream

    travel_to Time.utc(2026, 10, 13, 12)
    get home_path

    assert_select ".desk-todo a[href=?]", course_path(@course, tab: "details"), text: "Add"
    assert_select ".desk-todo-foot", count: 0
  end

  test "cannot dismiss another student's course or an unknown kind" do
    post dismissal_path, params: { course_id: courses(:compilers).id, kind: "add_class_times" }, as: :turbo_stream
    assert_response :not_found

    post dismissal_path, params: { course_id: @course.id, kind: "get_ahead" }, as: :turbo_stream
    assert_response :bad_request

    assert_not Dismissal.exists?
  end

  test "plain form submissions return to the selected day" do
    post dismissal_path, params: { course_id: @course.id, kind: "add_exam", date: "2026-10-07" }

    assert_redirected_to home_path(date: "2026-10-07")
    assert_equal "add_exam", @user.dismissals.sole.kind
  end
end
