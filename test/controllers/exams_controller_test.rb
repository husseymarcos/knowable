require "test_helper"

class ExamsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:ada)
    @course = courses(:physics)
    sign_in_as @user
  end

  test "adding an exam swaps in the countdown without a full reload" do
    assert_difference -> { @course.exams.count }, 1 do
      post course_exams_path(@course),
        params: { exam: { title: "Midterm", date: (Date.current + 7).iso8601 } },
        headers: { "Accept" => "text/vnd.turbo-stream.html, text/html" }
    end

    assert_response :success
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    assert_select "turbo-stream[action='replace'][target=?]", ActionView::RecordIdentifier.dom_id(@course, :exams)
    assert_includes response.body, "exam-countdown"
    assert_includes response.body, "Midterm"
    assert_includes response.body, "<strong>7</strong>"
  end

  test "the filled exams tab keeps the countdown and edit controls" do
    @course.exams.create!(title: "Midterm", date: Date.current + 7)
    @course.exams.create!(title: "Final", date: Date.current + 30)

    get course_path(@course, tab: "exams")

    assert_response :success
    assert_select ".exam-empty", count: 0
    assert_select ".exam-countdown h2", "Midterm"
    assert_select ".exam-list", text: /Final/
    assert_select "#exams > details", count: 2
    assert_select "#exams > details form[action=?]", course_exam_path(@course, @course.exams.first)
    assert_select "#exams button[type='submit']", text: "Remove exam", count: 2
  end

  test "updating an exam from the filled tab swaps the countdown" do
    exam = @course.exams.create!(title: "Midterm", date: Date.current + 7)

    patch course_exam_path(@course, exam),
      params: { exam: { title: "Final", date: (Date.current + 14).iso8601 } },
      headers: { "Accept" => "text/vnd.turbo-stream.html, text/html" }

    assert_response :success
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    assert_includes response.body, "Final"
    assert_equal "Final", exam.reload.title
  end

  test "the calendar keeps its own redirect when Turbo offers a stream" do
    travel_to Time.utc(2026, 10, 6, 12)

    post course_exams_path(@course),
      params: { exam: { title: "Midterm", date: "2026-10-20" }, return_to: "calendar" },
      headers: { "Accept" => "text/vnd.turbo-stream.html, text/html" }

    assert_redirected_to calendar_path(month: "2026-10", date: "2026-10-20")
  end
end
