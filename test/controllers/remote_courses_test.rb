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

  test "onboarding creates and edits remote meeting details" do
    get onboarding_path
    assert_select "input[type='radio'][name='course[remote]']"
    assert_select "input[type='url'][name='course[meeting_url]']"

    post onboarding_path, params: { course: { name: "Remote physics", remote: "true", meeting_url: @url } }
    assert_redirected_to onboarding_path
    course = @user.courses.find_by!(name: "Remote physics")
    assert_equal @url, course.meeting_link

    get onboarding_path(step: 3)
    assert_select "a[href=?]", @url, text: "Join meeting ↗"

    patch onboarding_path, params: { course: { remote: "true", meeting_url: "" } }
    assert_redirected_to onboarding_path
    assert course.reload.remote?
    assert_nil course.meeting_link
    get course_path(course, tab: "details")
    assert_select "#course-panel-details #settings-row-where", text: /In person/
    assert_select "#course-panel-details input[name='course[meeting_url]']", count: 1
  end

  test "next class banner joins remote meetings and falls back when no meeting is available" do
    travel_to Time.utc(2026, 10, 5, 12) do
      sign_in_as users(:ada)
      course = courses(:physics)
      course.update!(remote: true, meeting_url: @url, class_days: [1], class_time: "09:10")

      get home_path
      assert_select ".next-class-reminder a[href=?][target='_blank'][rel='noopener noreferrer']", @url, text: /Join meeting/

      course.update!(remote: false)
      get home_path
      assert_select ".next-class-reminder a[href=?]", course_path(course), text: "Physics"
      assert_select ".next-class-reminder a[href=?]", @url, count: 0

      course.update!(remote: true, meeting_url: "")
      get home_path
      assert_select ".next-class-reminder a[href=?]", course_path(course), text: "Physics"
      assert_select ".next-class-reminder a[target='_blank']", count: 0
    end
  end
end
