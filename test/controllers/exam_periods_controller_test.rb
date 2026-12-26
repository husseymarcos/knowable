require "test_helper"

class ExamPeriodsControllerTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.utc(2026, 10, 5, 12)
    @user = users(:ada)
    @course = courses(:physics)
    sign_in_as @user
  end

  test "starts an exam period with final exams and paused courses in one save" do
    @course.exams.create!(title: "Midterm", date: Date.new(2026, 10, 12))
    paused = @user.courses.create!(name: "Biology")
    final_date = Date.new(2026, 10, 20)

    assert_difference -> { ExamPeriod.count }, 1 do
      post exam_period_path, params: {
        exam_period: { starts_on: "2026-10-05", ends_on: "2026-10-21", break_weeks: "1", daily_minutes: "120" },
        finals: {
          @course.id.to_s => { date: final_date.iso8601, has_final: "1" },
          paused.id.to_s => { has_final: "0" }
        }
      }
    end

    period = ExamPeriod.order(:id).last
    assert_equal Date.new(2026, 10, 5), period.starts_on
    assert_equal Date.new(2026, 10, 21), period.ends_on
    assert_equal Date.new(2026, 10, 28), period.break_ends_on
    assert_equal 120, period.daily_minutes
    assert_equal [ paused.id ], period.paused_course_ids
    assert_equal final_date, @course.exams.order(:date).last.date
    assert_redirected_to calendar_path(month: "2026-10", date: "2026-10-05")
    assert_equal "Exam period started. Classes are paused until your break ends.", flash[:notice]
  end

  test "an edited final keeps its record when a midterm shares its date" do
    @course.exams.create!(title: "Midterm", date: Date.new(2026, 10, 13))
    final = @course.exams.create!(title: "Computer Science final", date: Date.new(2026, 10, 13))

    post exam_period_path, params: {
      exam_period: { starts_on: "2026-10-05", ends_on: "2026-10-13", break_weeks: "1", daily_minutes: "120" },
      finals: { @course.id.to_s => { date: "2026-10-12", has_final: "1" } }
    }

    period = @user.exam_periods.order(:id).last
    assert_equal [ final.id ], period.final_exam_ids
    assert_equal Date.new(2026, 10, 12), final.reload.date
    assert_equal [ final ], period.exams

    get calendar_path(month: "2026-10", setup: 1)
    assert_select "#final-date-#{@course.id}[value='2026-10-12']"
  end

  test "a stale setup form keeps a final stored for an omitted course" do
    other = @user.courses.create!(name: "Biology")
    midterm = other.exams.create!(title: "Biology midterm", date: Date.new(2026, 10, 13))
    final = other.exams.create!(title: "Biology final", date: Date.new(2026, 10, 13))
    period_attributes = { starts_on: "2026-10-05", ends_on: "2026-10-13", break_weeks: "1", daily_minutes: "120" }

    post exam_period_path, params: {
      exam_period: period_attributes,
      finals: {
        @course.id.to_s => { date: "2026-10-12", has_final: "1" },
        other.id.to_s => { date: "2026-10-12", has_final: "1" }
      }
    }
    period = @user.exam_periods.order(:id).last
    assert_includes period.final_exam_ids, final.id

    patch exam_period_path, params: {
      exam_period: period_attributes,
      finals: { @course.id.to_s => { date: "2026-10-12", has_final: "1" } }
    }
    period.reload
    assert_includes period.paused_course_ids, other.id
    assert_includes period.final_exam_ids, final.id

    patch exam_period_path, params: {
      exam_period: period_attributes,
      finals: {
        @course.id.to_s => { date: "2026-10-12", has_final: "1" },
        other.id.to_s => { date: "2026-10-11", has_final: "1" }
      }
    }
    period.reload
    assert_not_includes period.paused_course_ids, other.id
    assert_equal Date.new(2026, 10, 11), final.reload.date
    assert_equal Date.new(2026, 10, 13), midterm.reload.date
  end

  test "ending early starts the break today" do
    period = create_period

    travel_to Time.utc(2026, 10, 10, 12) do
      patch end_early_exam_period_path
    end

    period.reload
    assert_equal Date.new(2026, 10, 10), period.ends_on
    assert_equal Date.new(2026, 10, 17), period.break_ends_on
    assert_redirected_to calendar_path(month: "2026-10", date: "2026-10-10")
    assert_equal "Exam period ended early. Your break starts today.", flash[:notice]
  end

  private
    def create_period(attributes = {})
      @user.exam_periods.create!({
        starts_on: Date.new(2026, 10, 5),
        ends_on: Date.new(2026, 10, 20),
        break_ends_on: Date.new(2026, 10, 27),
        daily_minutes: 120,
        paused_course_ids: []
      }.merge(attributes))
    end
end
