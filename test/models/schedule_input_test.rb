require "test_helper"

class ScheduleInputTest < ActiveSupport::TestCase
  setup do
    travel_to Time.utc(2026, 10, 5, 12)
    @user = users(:ada)
    @course = courses(:physics)
  end

  test "a change to a planner input rebuilds the plan once and other columns do not" do
    exam = nil
    assert_equal 1, rebuilds { exam = @course.exams.create!(title: "Midterm", date: Date.new(2026, 10, 20)) }
    assert_equal 0, rebuilds { exam.update!(title: "Midterm exam", topics: "Forces") }
    assert_equal 1, rebuilds { exam.update!(date: Date.new(2026, 10, 21)) }
    assert_equal 1, rebuilds { exam.destroy! }
  end

  test "creating a course or a path leaves the plan alone until its inputs change" do
    course = nil
    assert_equal 0, rebuilds { course = @user.courses.create!(name: "Biology", class_days: [ 1 ], class_time: "09:00") }
    assert_equal 1, rebuilds { course.update!(class_time: "10:00") }
    assert_equal 0, rebuilds { course.update!(name: "Cell biology") }
    assert_equal 1, rebuilds { @user.update!(study_minutes: 45) }
    assert_equal 0, rebuilds { @user.update!(name: "Ada L.") }
  end

  test "a batch rebuilds each touched student once, after the block" do
    inside = nil
    count = rebuilds do
      StudySchedule.batch do
        @course.exams.create!(title: "Midterm", date: Date.new(2026, 10, 20))
        @course.exams.create!(title: "Final", date: Date.new(2026, 11, 20))
        @user.update!(study_minutes: 45)
        inside = rebuilds { StudySchedule.batch { @course.update!(class_days: [ 2 ], class_time: "08:00") } }
      end
    end

    assert_equal 0, inside, "a nested batch joins the outer one"
    assert_equal 1, count
  end

  test "a batch that raises rolls back, rebuilds nothing and leaves later saves rebuilding again" do
    count = rebuilds do
      assert_raises(RuntimeError) do
        StudySchedule.batch do
          @course.exams.create!(title: "Midterm", date: Date.new(2026, 10, 20))
          raise "stop"
        end
      end
    end

    assert_equal 0, count
    assert_not @course.exams.exists?(title: "Midterm")
    assert_equal 1, rebuilds { @course.exams.create!(title: "Final", date: Date.new(2026, 11, 20)) }
  end

  test "destroying a course rebuilds once for the course, not for each child" do
    path = @course.create_learning_path!(status: :ready)
    StudySession.publish!(path, milestones: [ { "title" => "Forces", "minutes" => 15 }, { "title" => "Energy", "minutes" => 15 } ])
    @course.exams.create!(title: "Midterm", date: Date.new(2026, 10, 20))

    assert_equal 1, rebuilds { @course.destroy! }
  end

  test "publishing a plan rebuilds once for all its sessions" do
    path = @course.create_learning_path!(status: :ready)
    milestones = 4.times.map { |index| { "title" => "Topic #{index}", "minutes" => 15 } }

    assert_equal 1, rebuilds { StudySchedule.batch { StudySession.publish!(path, milestones: milestones) } }
    assert_equal 1, rebuilds { StudySession.publish!(path, milestones: milestones, start: 4) }
    assert path.study_sessions.where.not(scheduled_on: nil).exists?
  end

  test "configuring an exam period with several finals rebuilds once" do
    other = @user.courses.create!(name: "Biology")
    period = @user.exam_periods.new

    count = rebuilds do
      period.configure!(
        starts_on: "2026-10-05", ends_on: "2026-10-20", break_weeks: "1", daily_minutes: "120",
        finals: {
          @course.id => { date: "2026-10-15", has_final: true },
          other.id => { date: "2026-10-18", has_final: true }
        }
      )
    end

    assert_equal 1, count
    assert_equal 2, period.final_exam_ids.size
  end

  test "a rough check-in with a retake rebuilds once for the retake and the period's new final" do
    exam = @course.exams.create!(title: "Final", date: Date.new(2026, 10, 4))
    period = @user.exam_periods.create!(
      starts_on: Date.new(2026, 10, 1), ends_on: Date.new(2026, 10, 20),
      break_ends_on: Date.new(2026, 10, 27), daily_minutes: 120, final_exam_ids: [ exam.id ]
    )

    assert_equal 1, rebuilds { exam.record_check_in!(outcome: "rough", retake: true, retake_on: "2026-10-15") }
    retake = exam.retakes.sole
    assert_equal [ retake.id ], period.reload.final_exam_ids
  end

  private
    def rebuilds(&block)
      count = 0
      ActiveSupport::Notifications.subscribed(->(*) { count += 1 }, "rebuild.study_schedule", &block)
      count
    end
end
