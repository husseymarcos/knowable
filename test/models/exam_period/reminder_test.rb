require "test_helper"

class ExamPeriod::ReminderTest < ActiveSupport::TestCase
  setup do
    travel_to Time.utc(2026, 10, 5, 12)
    @user = users(:ada)
    @user.update!(study_timezone: "UTC")
    @course = courses(:physics)
    @period = create_period
    @exam = @course.exams.create!(title: "Physics final", date: Date.new(2026, 10, 9))
    @path = @course.learning_path || @course.create_learning_path!(status: :ready)
    @session = @path.study_sessions.create!(topic: "Forces", position: 0, minutes: 120)
    @session.update_column(:scheduled_on, Date.new(2026, 10, 5))
  end

  test "the morning reminder puts today's plan and the nearest final on one line" do
    reminder = build_reminder(:morning, on: Date.new(2026, 10, 5))

    assert_predicate reminder, :deliverable?
    assert_equal "Today's exam plan", reminder.title
    assert_equal "2h today · Physics final in 4 days", reminder.body
  end

  test "the morning reminder says when the final is today" do
    reminder = build_reminder(:morning, on: Date.new(2026, 10, 9))

    assert_equal "No lessons today · Physics final today", reminder.body
  end

  test "the exam-eve reminder goes out the evening before a final" do
    reminder = build_reminder(:exam_eve, on: Date.new(2026, 10, 8))

    assert_predicate reminder, :deliverable?
    assert_equal "Good luck tomorrow", reminder.title
    assert_equal "Physics final tomorrow. You've put in the work — rest well.", reminder.body
  end

  test "the exam-eve reminder is quiet on other evenings" do
    reminder = build_reminder(:exam_eve, on: Date.new(2026, 10, 7))

    assert_not_predicate reminder, :deliverable?
  end

  test "every reminder is muted during the break" do
    assert_not_predicate build_reminder(:morning, on: Date.new(2026, 10, 17)), :deliverable?
    assert_not_predicate build_reminder(:exam_eve, on: Date.new(2026, 10, 17)), :deliverable?
  end

  test "the reminder follows the final's course language" do
    @course.update!(language: "es")

    assert_equal "2h hoy · Physics final en 4 días", build_reminder(:morning, on: Date.new(2026, 10, 5)).body
  end

  test "a paused course's final does not trigger reminders" do
    @period.update!(paused_course_ids: [ @course.id ])

    assert_not_predicate build_reminder(:exam_eve, on: Date.new(2026, 10, 8)), :deliverable?
    assert_equal "No lessons today", build_reminder(:morning, on: Date.new(2026, 10, 5)).body
  end

  test "an answered final does not trigger reminders" do
    @exam.update!(outcome: "good")

    assert_not_predicate build_reminder(:exam_eve, on: Date.new(2026, 10, 8)), :deliverable?
    assert_equal "2h today", build_reminder(:morning, on: Date.new(2026, 10, 5)).body
  end

  private
    def build_reminder(kind, on:)
      ExamPeriod::Reminder.new(@user, kind: kind, on: on)
    end

    def create_period
      @user.exam_periods.create!(
        starts_on: Date.new(2026, 10, 5), ends_on: Date.new(2026, 10, 16),
        break_ends_on: Date.new(2026, 10, 23), daily_minutes: 120
      )
    end
end
