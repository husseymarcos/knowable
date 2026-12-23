require "test_helper"

class StudyPathTest < ActiveSupport::TestCase
  setup do
    travel_to Time.utc(2026, 10, 6, 12)
    @user = users(:ada)
    @course = courses(:physics)
    @plan = @course.create_learning_path!(status: :ready)
  end

  test "finished lessons come first, then today, then each day ahead with its exams" do
    older = add_session("Older", on: 1, completed_at: Time.utc(2026, 10, 1, 12))
    newer = add_session("Newer", on: 5, completed_at: Time.utc(2026, 10, 5, 12))
    done_today = add_session("Done today", on: 9, completed_at: Time.current)
    now = add_session("Now", on: 6)
    later = add_session("Later", on: 8)
    exam = @course.exams.create!(title: "Midterm", date: Date.new(2026, 10, 8))
    final = @course.exams.create!(title: "Final", date: Date.new(2026, 10, 20))
    @plan.study_sessions.where(id: now.id).update_all(scheduled_on: Date.new(2026, 10, 6))
    @plan.study_sessions.where(id: later.id).update_all(scheduled_on: Date.new(2026, 10, 8))

    path = StudyPath.new(@user)

    assert_equal [ older, newer ], path.finished
    assert_equal [ done_today, now ], path.current
    assert_equal now, path.next_session
    assert_equal [ Date.new(2026, 10, 8), Date.new(2026, 10, 20) ], path.days.map(&:date)
    assert_equal [ [ later ], [] ], path.days.map(&:sessions)
    assert_equal [ [ exam ], [ final ] ], path.days.map(&:exams)
    assert_not path.done_for_today?
  end

  test "the lesson after today's is still up next once today is done" do
    add_session("Done", on: 6, completed_at: Time.current)
    later = add_session("Later", on: 8)

    path = StudyPath.new(@user)

    assert path.done_for_today?
    assert_nil path.next_session
    assert_equal later, path.next_up
  end

  test "a lesson missed yesterday moves forward on any page that shows the path" do
    missed = add_session("Missed", on: 5)

    assert_equal missed, StudyPath.new(@user, course: @course).next_session
  end

  test "lessons without a day are unplaced, unless their course is paused for exams" do
    stuck = add_session("No room", on: 6)
    stuck.update_column(:scheduled_on, nil)
    assert_equal [ stuck ], StudyPath.new(@user).unplaced

    @user.exam_periods.create!(starts_on: Date.new(2026, 10, 5), ends_on: Date.new(2026, 10, 16),
      break_ends_on: Date.new(2026, 10, 23), daily_minutes: 120, paused_course_ids: [ @course.id ])
    stuck.update_column(:scheduled_on, nil)
    assert_empty StudyPath.new(@user).unplaced
  end

  test "only the latest answer to a problem decides whether a lesson needs another look" do
    lesson = create_ready_lesson(topic: "Forces", exercises: [ { "question" => "Which force?", "answer" => "Gravity." } ])
    lesson.study_session.update!(completed_at: 1.day.ago)
    answer(lesson, "needs_practice")
    assert StudyPath.new(@user).needs_another_look?(lesson.study_session)

    answer(lesson, "correct")
    assert_not StudyPath.new(@user).needs_another_look?(lesson.study_session)
  end

  test "a course path holds that course alone and never another student's lessons" do
    mine = add_session("Mine", on: 6)
    other = @user.courses.create!(name: "History")
    history = (other.learning_path || other.create_learning_path!).study_sessions.create!(topic: "Rome", position: 0, minutes: 15)
    (courses(:compilers).learning_path || courses(:compilers).create_learning_path!).study_sessions.create!(topic: "Secret", position: 0, minutes: 15)
    [ mine, history ].each { |session| session.update_column(:scheduled_on, Date.new(2026, 10, 6)) }

    assert_equal [ mine, history ].sort_by(&:id), StudyPath.new(@user).current.sort_by(&:id)
    assert_equal [ mine ], StudyPath.new(@user, course: @course).current
  end

  private
    def add_session(topic, on:, completed_at: nil)
      position = (@plan.study_sessions.maximum(:position) || -1) + 1
      @plan.study_sessions.create!(topic: topic, position: position, minutes: 15, completed_at: completed_at)
        .tap { |session| session.update_column(:scheduled_on, Date.new(2026, 10, on)) }
    end

    def answer(lesson, outcome)
      lesson.attempts.create!(lesson_revision: lesson.current_revision, exercise_index: 0, response_text: "Gravity", submission_token: SecureRandom.uuid)
        .update_columns(status: "ready", outcome: outcome, feedback: "Noted.")
    end
end
