require "test_helper"

class ClassMeetingsTest < ActiveSupport::TestCase
  setup do
    travel_to Time.utc(2026, 10, 1, 12) # Thursday, 09:00 in Buenos Aires
    @user = users(:ada)
    @user.update!(study_timezone: "America/Argentina/Buenos_Aires")
    @course = courses(:physics)
    @course.update!(class_days: [ 1, 4 ], class_time: "10:30") # Mondays and Thursdays
  end

  test "the next meeting is the next class time that has not started" do
    assert_equal Time.utc(2026, 10, 1, 13, 30), meetings.next_at
    assert_equal Time.utc(2026, 10, 5, 13, 30), meetings.next_at(from: Time.utc(2026, 10, 1, 14))
    assert_equal Date.new(2026, 10, 1), meetings.next_date

    travel_to Time.utc(2026, 10, 1, 14) do
      assert_equal Date.new(2026, 10, 5), meetings.next_date, "today's class has started"
    end
  end

  test "a course without a class time has no meetings but the plan still knows its next class day" do
    @course.update!(class_time: nil)

    assert_nil meetings.next_at
    assert_empty meetings.dates(Date.new(2026, 10, 1)..Date.new(2026, 10, 31))
    assert_equal Date.new(2026, 10, 5), meetings.next_date
  end

  test "an exam period and its break have no meetings" do
    @user.exam_periods.create!(
      starts_on: Date.new(2026, 10, 2), ends_on: Date.new(2026, 10, 9),
      break_ends_on: Date.new(2026, 10, 15), daily_minutes: 120
    )

    assert_equal Time.utc(2026, 10, 1, 13, 30), meetings.next_at
    assert_nil meetings.next_at(from: Time.utc(2026, 10, 1, 14)), "the week ahead is all exam period"
    assert_nil meetings.next_at(from: Time.utc(2026, 10, 14, 14)), "the last paused day shows no class, even the one after it"
    travel_to Time.utc(2026, 10, 5, 12) do # a paused Monday, before its 10:30 class
      assert_nil meetings.next_at
      assert_equal Date.new(2026, 10, 5), meetings.next_date, "the plan ranks by the class days as written"
    end
    assert_equal [ Date.new(2026, 10, 1), Date.new(2026, 10, 15), Date.new(2026, 10, 19) ],
      meetings.dates(Date.new(2026, 10, 1)..Date.new(2026, 10, 19))
  end

  private
    def meetings = ClassMeetings.new(@course, clock: StudyClock.new(@user))
end
