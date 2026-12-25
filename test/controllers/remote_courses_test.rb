require "test_helper"

class RemoteCoursesTest < ActionDispatch::IntegrationTest
  setup do
    @url = "https://meet.google.com/abc-defg-hij"
    @user = users(:new_student)
    sign_in_as @user
  end

  test "new courses and course info save and display a remote meeting" do
    get new_course_path
    assert_select "input[type='radio'][name='course[remote]']"
    assert_select "input[type='url'][name='course[meeting_url]']"

    post courses_path, params: { course: { name: "Remote physics", remote: "true", meeting_url: @url } }
    course = @user.courses.find_by!(name: "Remote physics")
    assert_redirected_to course
    assert course.remote?
    assert_equal @url, course.meeting_url

    get course_path(course, tab: "details")
    assert_select "#settings-row-where", text: /Online/

    assert_select "#course-panel-details input[type='radio'][name='course[remote]'][value='true'][checked]"
    assert_select "#course-panel-details input[name='course[meeting_url]'][value=?]", @url

    patch course_path(course), params: { course: { meeting_url: "javascript:alert(1)" } }
    assert_response :unprocessable_content
    assert_equal @url, course.reload.meeting_url

    patch course_path(course), params: { row: "where", course: { remote: "false" } }
    assert_redirected_to course_path(course, tab: "details")
    get course_path(course, tab: "details")
    assert_select "#course-panel-details"
    assert_select "a[href=?]", @url, count: 0
  end
end
