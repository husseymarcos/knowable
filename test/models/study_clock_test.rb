require "test_helper"

class StudyClockTest < ActiveSupport::TestCase
  setup do
    @user = users(:ada)
    @user.update!(study_timezone: "America/Argentina/Buenos_Aires")
  end

  test "today and the hour follow the student's study timezone" do
    travel_to Time.utc(2026, 10, 6, 2) do # 23:00 on Oct 5 in Buenos Aires
      clock = StudyClock.new(@user)

      assert_equal Date.new(2026, 10, 5), clock.today
      assert_equal :night, clock.time_of_day
      assert_equal Date.new(2026, 10, 5), clock.date_of(Time.utc(2026, 10, 6, 1))
      assert_equal Time.utc(2026, 10, 5, 3), clock.start_of(Date.new(2026, 10, 5))
    end
  end

  test "the phase runs semester, exam period, break, then semester again" do
    travel_to Time.utc(2026, 10, 1, 12)
    paused = @user.courses.create!(name: "History")
    @user.exam_periods.create!(
      starts_on: Date.new(2026, 10, 5), ends_on: Date.new(2026, 10, 16),
      break_ends_on: Date.new(2026, 10, 23), daily_minutes: 120, paused_course_ids: [ paused.id ]
    )
    clock = StudyClock.new(@user)

    assert_equal :semester, clock.phase
    assert_equal :exam_period, clock.phase(Date.new(2026, 10, 5))
    assert_equal :exam_period, clock.phase(Date.new(2026, 10, 15))
    assert_equal :break, clock.phase(Date.new(2026, 10, 16))
    assert_equal :break, clock.phase(Date.new(2026, 10, 22))
    assert_equal :semester, clock.phase(Date.new(2026, 10, 23))
    assert_not clock.classes_paused?
    assert clock.classes_paused?(Date.new(2026, 10, 22))
    assert_not clock.course_paused?(paused)
    assert clock.course_paused?(paused, on: Date.new(2026, 10, 10))
    assert_not clock.course_paused?(courses(:physics), on: Date.new(2026, 10, 10))

    travel_to Time.utc(2026, 10, 18, 12) do
      assert StudyClock.new(@user).break?
    end
    travel_to Time.utc(2026, 10, 24, 12) do
      assert_nil StudyClock.new(@user).exam_period
      assert_equal :semester, StudyClock.new(@user).phase
    end
  end
end
