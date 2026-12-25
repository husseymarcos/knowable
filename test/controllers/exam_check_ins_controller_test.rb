require "test_helper"

class ExamCheckInsControllerTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.utc(2026, 10, 14, 12)
    @user = users(:ada)
    sign_in_as @user
    @course = @user.courses.create!(name: "Computer Science", emoji: "💻")
    @course.learning_path.update!(status: :ready)
    @course.learning_path.study_sessions.create!(position: 0, topic: "Recursion", minutes: 30)
    @exam = @course.exams.create!(title: "Computer Science final", date: Date.new(2026, 10, 13))
    @period = @user.exam_periods.create!(
      starts_on: Date.new(2026, 10, 8),
      ends_on: Date.new(2026, 10, 16),
      break_ends_on: Date.new(2026, 10, 23),
      daily_minutes: 120,
      final_exam_ids: [ @exam.id ]
    )
  end

  test "went well saves the outcome and drops the course from the plan" do
    patch exam_check_in_path(@exam), params: { outcome: "good" }

    assert_equal "good", @exam.reload.outcome
    assert_empty ExamPeriod.find(@period.id).exams
    assert_redirected_to home_path
    assert_equal "Good to hear. Computer Science is off your exam-period plan.", flash[:notice]
  end

  test "rough with a retake creates an exam, keeps the course and rebuilds the schedule" do
    retake_on = Date.new(2026, 10, 22)
    @user.update_column(:schedule_refreshed_on, Date.new(2020, 1, 1))

    assert_difference -> { Exam.count }, 1 do
      patch exam_check_in_path(@exam), params: { outcome: "rough", retake: "yes", retake_on: retake_on.iso8601 }
    end

    assert_equal "rough", @exam.reload.outcome
    retake = @course.exams.order(:id).last
    assert_equal "Computer Science retake", retake.title
    assert_equal retake_on, retake.date
    assert_equal @exam, retake.retake_of

    period = ExamPeriod.find(@period.id)
    assert_includes period.final_exam_ids, retake.id
    assert_not_includes period.final_exam_ids, @exam.id
    assert_equal [ retake ], period.exams
    assert_equal Date.new(2026, 10, 14), @user.reload.schedule_refreshed_on
    assert_redirected_to home_path
    assert_equal "Retake saved. Computer Science stays in your plan with a new date.", flash[:notice]
  end
end
