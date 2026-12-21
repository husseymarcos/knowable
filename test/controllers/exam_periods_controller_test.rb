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

  test "a course without an existing exam gets a final exam" do
    course = @user.courses.create!(name: "Biology")

    post exam_period_path, params: {
      exam_period: { starts_on: "2026-10-05", ends_on: "2026-10-16", break_weeks: "0", daily_minutes: "180" },
      finals: { course.id.to_s => { date: "2026-10-15", has_final: "1" } }
    }

    exam = course.exams.last
    assert_equal "Biology final", exam.title
    assert_equal Date.new(2026, 10, 15), exam.date
    assert_not_includes ExamPeriod.last.paused_course_ids, course.id
    assert_includes ExamPeriod.last.paused_course_ids, @course.id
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

  test "pausing and resuming a course keeps the final setup chose" do
    midterm = @course.exams.create!(title: "Midterm", date: Date.new(2026, 10, 13))
    final = @course.exams.create!(title: "Computer Science final", date: Date.new(2026, 10, 13))
    period_attributes = { starts_on: "2026-10-05", ends_on: "2026-10-13", break_weeks: "1", daily_minutes: "120" }

    post exam_period_path, params: {
      exam_period: period_attributes,
      finals: { @course.id.to_s => { date: "2026-10-12", has_final: "1" } }
    }
    period = @user.exam_periods.order(:id).last
    assert_equal [ final.id ], period.final_exam_ids
    assert_equal Date.new(2026, 10, 12), final.reload.date

    patch exam_period_path, params: {
      exam_period: period_attributes,
      finals: { @course.id.to_s => { has_final: "0" } }
    }
    period.reload
    assert_includes period.paused_course_ids, @course.id
    assert_equal [ final.id ], period.final_exam_ids

    get calendar_path(month: "2026-10", setup: 1)
    assert_select "#final-date-#{@course.id}[value='2026-10-12']"

    patch exam_period_path, params: {
      exam_period: period_attributes,
      finals: { @course.id.to_s => { date: "2026-10-11", has_final: "1" } }
    }
    period.reload
    assert_not_includes period.paused_course_ids, @course.id
    assert_equal [ final.id ], period.final_exam_ids
    assert_equal Date.new(2026, 10, 11), final.reload.date
    assert_equal Date.new(2026, 10, 13), midterm.reload.date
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

  test "rejects an end that is not after the start" do
    assert_no_difference -> { ExamPeriod.count } do
      post exam_period_path, params: {
        exam_period: { starts_on: "2026-10-05", ends_on: "2026-10-05", break_weeks: "1", daily_minutes: "120" },
        finals: {}
      }
    end

    assert_redirected_to calendar_path
    assert_equal "Ends on must be after the start date", flash[:alert]
  end

  test "rejects a second active or upcoming period" do
    create_period

    assert_no_difference -> { ExamPeriod.count } do
      post exam_period_path, params: {
        exam_period: { starts_on: "2026-10-06", ends_on: "2026-10-18", break_weeks: "1", daily_minutes: "120" },
        finals: {}
      }
    end

    assert_equal "You already have an exam period or break scheduled.", flash[:alert]
  end

  test "updates the dates of the current period" do
    period = create_period

    patch exam_period_path, params: {
      exam_period: { starts_on: "2026-10-06", ends_on: "2026-10-22", break_weeks: "2", daily_minutes: "240" },
      finals: {}
    }

    assert_redirected_to calendar_path(month: "2026-10", date: "2026-10-06")
    period.reload
    assert_equal Date.new(2026, 10, 6), period.starts_on
    assert_equal Date.new(2026, 10, 22), period.ends_on
    assert_equal Date.new(2026, 11, 5), period.break_ends_on
    assert_equal 240, period.daily_minutes
    assert_equal "Exam period updated. Your calendar and plan now match.", flash[:notice]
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

  test "turning off removes the current period" do
    period = create_period

    assert_difference -> { ExamPeriod.count }, -1 do
      delete exam_period_path
    end

    assert_not ExamPeriod.exists?(period.id)
    assert_redirected_to calendar_path
    assert_equal "Exam period turned off. Your classes are back.", flash[:notice]
  end

  test "the calendar shows the header summary, bands and dots and hides class chips" do
    @course.update!(class_days: [ 1 ], class_time: "10:00")
    create_period

    get calendar_path(month: "2026-10")

    assert_response :success
    assert_select ".desk-head p", "Day 1 of your exam period · classes paused until Oct 27"
    assert_select ".exam-days i.is-today", count: 1
    assert_select "td.is-exam-period", minimum: 1
    assert_select "td.is-break-band", minimum: 1
    assert_select ".calendar-band-label.is-exam", minimum: 1
    assert_select ".calendar-band-label.is-break", minimum: 1
    assert_select "td.is-exam-period .calendar-chip.is-class, td.is-break-band .calendar-chip.is-class", count: 0
    assert_select ".calendar-agenda-item.is-class", count: 0
    assert_select ".calendar-exam-button", text: /Exam period/
  end

  test "the setup modal preloads existing exams and the previous daily budget" do
    @course.exams.create!(title: "Final", date: Date.new(2026, 10, 18))
    paused = @user.courses.create!(name: "Biology")
    travel_to Time.utc(2026, 9, 30, 12) do
      old = @user.exam_periods.new(starts_on: Date.new(2026, 8, 1), ends_on: Date.new(2026, 8, 12), break_ends_on: Date.new(2026, 8, 19), daily_minutes: 180)
      old.save!
    end
    travel_to Time.utc(2026, 10, 5, 12)

    get calendar_path(month: "2026-10", setup: 1)

    assert_response :success
    assert_select "dialog.exam-setup"
    assert_select "#exam-period-ends[value='2026-10-19']"
    assert_select "#final-date-#{@course.id}[value='2026-10-18']"
    assert_select "#final-switch-#{paused.id}:not([checked])"
    assert_select "#exam-daily-180[checked]"
    assert_select "[data-exam-period-auto-open-value='true']"
  end

  test "requires sign in" do
    delete session_path

    post exam_period_path, params: { exam_period: { starts_on: "2026-10-05", ends_on: "2026-10-16", break_weeks: "1", daily_minutes: "120" }, finals: {} }

    assert_redirected_to login_path(return_to: exam_period_path)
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
