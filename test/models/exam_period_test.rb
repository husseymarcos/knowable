require "test_helper"

class ExamPeriodTest < ActiveSupport::TestCase
  setup do
    travel_to Time.utc(2026, 10, 5, 12)
    @user = users(:ada)
  end

  test "a period runs from its start through the exam days and the break" do
    period = build_period

    assert period.valid?
    assert period.save
    assert period.during_exam_period?(Date.new(2026, 10, 5))
    assert period.during_exam_period?(Date.new(2026, 10, 19))
    assert_not period.during_exam_period?(Date.new(2026, 10, 20))
    assert period.during_break?(Date.new(2026, 10, 20))
    assert period.during_break?(Date.new(2026, 10, 26))
    assert_not period.during_break?(Date.new(2026, 10, 27))
    assert_equal 1, period.day_number(Date.new(2026, 10, 5))
    assert_equal 4, period.day_number(Date.new(2026, 10, 8))
  end

  test "ends must be after the start and the break cannot end before the exam period" do
    period = build_period(ends_on: Date.new(2026, 10, 5))
    assert_not period.valid?
    assert_includes period.errors[:ends_on], "must be after the start date"

    period = build_period(break_ends_on: Date.new(2026, 10, 19))
    assert_not period.valid?
    assert_includes period.errors[:break_ends_on], "must not end before the exam period"
  end

  test "a user has at most one active or upcoming period but keeps past periods" do
    build_period.save!

    overlapping = build_period(starts_on: Date.new(2026, 10, 6), ends_on: Date.new(2026, 10, 21), break_ends_on: Date.new(2026, 10, 28))
    assert_not overlapping.valid?
    assert_includes overlapping.errors[:base], "You already have an exam period or break scheduled."

    travel_to Time.utc(2026, 10, 28, 12) do
      next_period = build_period(starts_on: Date.new(2026, 10, 28), ends_on: Date.new(2026, 11, 10), break_ends_on: Date.new(2026, 11, 17))
      assert next_period.valid?, next_period.errors.full_messages.to_sentence
    end
  end

  test "paused courses belong to the period's user" do
    period = build_period(paused_course_ids: [ courses(:physics).id ])
    assert period.valid?

    period.paused_course_ids = [ courses(:compilers).id ]
    assert_not period.valid?
    assert_includes period.errors[:paused_course_ids], "must refer to your courses"
  end

  test "changing a period rebuilds the study schedule" do
    course = @user.courses.create!(name: "Final course")
    course.learning_path.update!(status: :ready)
    first = course.learning_path.study_sessions.create!(position: 0, topic: "First", minutes: 60)
    second = course.learning_path.study_sessions.create!(position: 1, topic: "Second", minutes: 60)
    course.exams.create!(title: "Final", date: Date.new(2026, 10, 9))
    period = build_period(daily_minutes: 120)
    period.save!
    assert_equal Date.new(2026, 10, 5), second.reload.scheduled_on

    period.update!(daily_minutes: 60)

    assert_equal Date.new(2026, 10, 5), first.reload.scheduled_on
    assert_equal Date.new(2026, 10, 6), second.reload.scheduled_on
  end

  test "each course's final is its latest-created exam when two share a date" do
    course = @user.courses.create!(name: "Same date")
    course.exams.create!(title: "Midterm", date: Date.new(2026, 10, 10))
    final = course.exams.create!(title: "Final", date: Date.new(2026, 10, 10))
    period = build_period
    period.save!

    assert_equal [ final ], period.exams
  end

  test "the stored final wins when another exam has a later date" do
    course = @user.courses.create!(name: "Stored final")
    final = course.exams.create!(title: "Final", date: Date.new(2026, 10, 12))
    course.exams.create!(title: "Midterm", date: Date.new(2026, 10, 13))
    period = build_period(final_exam_ids: [ final.id ])
    period.save!

    assert_equal [ final ], period.exams
  end

  test "a course whose stored final was deleted falls back to its latest exam" do
    kept_course = @user.courses.create!(name: "Kept final")
    kept_final = kept_course.exams.create!(title: "Kept final", date: Date.new(2026, 10, 11))
    course = @user.courses.create!(name: "Replacement final")
    final = course.exams.create!(title: "Final", date: Date.new(2026, 10, 12))
    replacement = course.exams.create!(title: "New final", date: Date.new(2026, 10, 14))
    period = build_period(final_exam_ids: [ kept_final.id, final.id ])
    period.save!
    final.destroy!

    assert_equal [ kept_final, replacement ], period.reload.exams
  end

  test "an answered final leaves the plan and a stored retake replaces it" do
    course = @user.courses.create!(name: "Answered final")
    final = course.exams.create!(title: "Final", date: Date.new(2026, 10, 12))
    period = build_period(final_exam_ids: [ final.id ])
    period.save!

    final.update!(outcome: "good")
    assert_empty ExamPeriod.find(period.id).exams

    retake = course.exams.create!(title: "Retake", date: Date.new(2026, 10, 18))
    ExamPeriod.find(period.id).update!(final_exam_ids: [ retake.id ])
    assert_equal [ retake ], ExamPeriod.find(period.id).exams
  end

  test "the break names its last day and offers a new semester only in the last two days" do
    period = build_period

    assert_equal Date.new(2026, 10, 26), period.break_last_day
    assert_not period.new_semester_prompt?(Date.new(2026, 10, 19))
    assert_not period.new_semester_prompt?(Date.new(2026, 10, 24))
    assert period.new_semester_prompt?(Date.new(2026, 10, 25))
    assert period.new_semester_prompt?(Date.new(2026, 10, 26))
    assert_not period.new_semester_prompt?(Date.new(2026, 10, 27))
  end

  test "the wrap-up reads exams, outcomes and study from the period record" do
    period = build_period(ends_on: Date.new(2026, 10, 16), break_ends_on: Date.new(2026, 10, 23))
    period.save!
    course = @user.courses.create!(name: "Computer Science")
    path = course.learning_path
    path.update!(status: :ready)
    learned = path.study_sessions.create!(position: 0, topic: "Recursion", minutes: 90)
    practiced = path.study_sessions.create!(position: 1, topic: "Graphs", minutes: 30)
    learned.update_columns(completed_at: Time.utc(2026, 10, 6, 12), scheduled_on: Date.new(2026, 10, 6))
    practiced.update_columns(completed_at: Time.utc(2026, 10, 7, 12), scheduled_on: Date.new(2026, 10, 7))
    path.study_sessions.create!(position: 0, topic: "Recursion", purpose: "review", minutes: 10, completed_at: Time.utc(2026, 10, 8, 12))
    path.study_sessions.create!(position: 2, topic: "First break day", minutes: 60, completed_at: Time.utc(2026, 10, 17, 12))
    path.study_sessions.create!(position: 3, topic: "After the break", minutes: 60, completed_at: Time.utc(2026, 10, 30, 12))
    final = course.exams.create!(title: "Computer Science final", date: Date.new(2026, 10, 10), outcome: "rough")
    retake = course.exams.create!(title: "Computer Science retake", date: Date.new(2026, 10, 30), retake_of: final)
    other = @user.courses.create!(name: "History")
    history_final = other.exams.create!(title: "History final", date: Date.new(2026, 10, 12), outcome: "good")
    period.update!(final_exam_ids: [ retake.id, history_final.id ])

    period = ExamPeriod.find(period.id)

    assert_equal [ final, history_final ], period.wrap_up_exams
    assert_equal 2, period.exams_taken
    assert_equal Date.new(2026, 10, 30), final.retake_date
    assert_equal 130, period.studied_minutes
    assert_equal 2, period.topics_covered
  end

  test "a checked-in retake stays on the original final's row" do
    period = build_period(ends_on: Date.new(2026, 10, 16), break_ends_on: Date.new(2026, 10, 23))
    period.save!
    course = @user.courses.create!(name: "Retake course")
    original = course.exams.create!(title: "Retake course final", date: Date.new(2026, 10, 10), outcome: "rough")
    retake = course.exams.create!(title: "Retake course retake", date: Date.new(2026, 10, 12), outcome: "good", retake_of: original)
    period.update!(final_exam_ids: [ retake.id ])

    assert_equal [ original ], period.wrap_up_exams
    assert_equal 1, period.exams_taken
    assert_equal "good", period.wrap_up_exams.first.wrap_up_outcome
  end

  test "an answered final keeps its course out of the unchecked fallback" do
    period = build_period(ends_on: Date.new(2026, 10, 16), break_ends_on: Date.new(2026, 10, 23))
    period.save!
    course = @user.courses.create!(name: "Answered course")
    answered = course.exams.create!(title: "Answered final", date: Date.new(2026, 10, 10), outcome: "good")
    course.exams.create!(title: "Another assessment", date: Date.new(2026, 10, 12))

    assert_equal [ answered ], period.wrap_up_exams
    assert_equal 1, period.exams_taken
  end

  test "the wrap-up leaves out paused courses and finals after the period ends" do
    period = build_period(ends_on: Date.new(2026, 10, 16), break_ends_on: Date.new(2026, 10, 23))
    paused = @user.courses.create!(name: "Paused course")
    paused_final = paused.exams.create!(title: "Paused final", date: Date.new(2026, 10, 10))
    late_course = @user.courses.create!(name: "Late course")
    late_final = late_course.exams.create!(title: "Late final", date: Date.new(2026, 10, 20))
    taken_course = @user.courses.create!(name: "Taken course")
    taken_final = taken_course.exams.create!(title: "Taken final", date: Date.new(2026, 10, 10))
    fallback_course = @user.courses.create!(name: "Fallback course")
    fallback_final = fallback_course.exams.create!(title: "Fallback final", date: Date.new(2026, 10, 11))
    period.assign_attributes(
      paused_course_ids: [ paused.id ],
      final_exam_ids: [ paused_final.id, late_final.id, taken_final.id ]
    )
    period.save!

    assert_equal [ taken_final, fallback_final ], period.wrap_up_exams
  end

  test "current_for finds the active period and ignores finished ones" do
    build_period.save!

    assert_equal Date.new(2026, 10, 5), StudyClock.new(@user).exam_period.starts_on
    assert_nil ExamPeriod.current_for(@user, on: Date.new(2026, 10, 27))
  end

  test "configure! saves the dates, budget, finals and paused courses in one save" do
    course = @user.courses.create!(name: "Biology")
    paused = @user.courses.create!(name: "History")

    period = @user.exam_periods.new
    period.configure!(
      starts_on: "2026-10-05",
      ends_on: Date.new(2026, 10, 20),
      break_weeks: "2",
      daily_minutes: "120",
      finals: {
        course.id => { date: "2026-10-18", has_final: true },
        paused.id => { has_final: false }
      }
    )

    assert period.persisted?
    assert_equal Date.new(2026, 10, 5), period.starts_on
    assert_equal Date.new(2026, 10, 20), period.ends_on
    assert_equal Date.new(2026, 11, 3), period.break_ends_on
    assert_equal 120, period.daily_minutes
    assert_includes period.paused_course_ids, paused.id
    assert_not_includes period.paused_course_ids, course.id
    final = course.exams.sole
    assert_equal "Biology final", final.title
    assert_equal Date.new(2026, 10, 18), final.date
    assert_equal [ final.id ], period.final_exam_ids
  end

  test "configure! keeps the stored paused courses when no finals are submitted" do
    paused = @user.courses.create!(name: "History")
    period = build_period(paused_course_ids: [ paused.id ])
    period.save!

    period.configure!(
      starts_on: "2026-10-06",
      ends_on: "2026-10-21",
      break_weeks: "1",
      daily_minutes: "240",
      finals: {}
    )

    assert_equal [ paused.id ], period.reload.paused_course_ids
    assert_equal Date.new(2026, 10, 21), period.ends_on
    assert_equal Date.new(2026, 10, 28), period.break_ends_on
    assert_equal 240, period.daily_minutes
  end

  test "configure! reuses the stored final when another exam shares its date" do
    course = @user.courses.create!(name: "Same date")
    midterm = course.exams.create!(title: "Midterm", date: Date.new(2026, 10, 13))
    final = course.exams.create!(title: "Final", date: Date.new(2026, 10, 13))
    period = build_period(final_exam_ids: [ final.id ])
    period.save!

    period.configure!(
      starts_on: "2026-10-05",
      ends_on: "2026-10-20",
      break_weeks: "1",
      daily_minutes: "120",
      finals: { course.id => { date: "2026-10-12", has_final: true } }
    )

    assert_equal [ final.id ], period.reload.final_exam_ids
    assert_equal Date.new(2026, 10, 12), final.reload.date
    assert_equal Date.new(2026, 10, 13), midterm.reload.date
  end

  test "end_early! starts the break on the given day and keeps its length" do
    period = build_period
    period.save!

    assert period.end_early!(on: Date.new(2026, 10, 10))

    assert_equal Date.new(2026, 10, 10), period.reload.ends_on
    assert_equal Date.new(2026, 10, 17), period.break_ends_on
  end

  test "end_early! refuses to move the end before the period starts" do
    period = build_period
    period.save!

    assert_not period.end_early!(on: Date.new(2026, 10, 1))

    assert_equal Date.new(2026, 10, 20), period.reload.ends_on
  end

  test "replace_final! swaps the answered final for a retake and ignores an unchanged list" do
    course = @user.courses.create!(name: "Swap")
    first = course.exams.create!(title: "First", date: Date.new(2026, 10, 10))
    second = course.exams.create!(title: "Second", date: Date.new(2026, 10, 12))
    period = build_period(final_exam_ids: [ first.id ])
    period.save!

    period.replace_final!(first, with: second)
    assert_equal [ second.id ], period.reload.final_exam_ids

    assert_no_changes -> { period.final_exam_ids } do
      period.replace_final!(first)
    end
  end

  test "paused_course? and active_final_for respect the plan and the pause window" do
    active = @user.courses.create!(name: "Active")
    paused = @user.courses.create!(name: "Paused")
    active_final = active.exams.create!(title: "Active final", date: Date.new(2026, 10, 10))
    paused.exams.create!(title: "Paused final", date: Date.new(2026, 10, 11))
    period = build_period(paused_course_ids: [ paused.id ])
    period.save!

    assert period.paused_course?(paused, on: Date.new(2026, 10, 6))
    assert_not period.paused_course?(paused, on: Date.new(2026, 10, 28))
    assert_not period.paused_course?(active, on: Date.new(2026, 10, 6))

    assert_equal active_final, period.active_final_for(active, on: Date.new(2026, 10, 6))
    assert_nil period.active_final_for(active, on: Date.new(2026, 10, 11))
    assert_nil period.active_final_for(paused, on: Date.new(2026, 10, 6))
  end

  test "pace_for scores the final only inside the exam period" do
    course = @user.courses.create!(name: "Pace")
    path = course.learning_path
    path.update!(status: :ready)
    10.times { |position| path.study_sessions.create!(position: position, topic: "Topic #{position}", minutes: 10) }
    exam = course.exams.create!(title: "Pace final", date: Date.new(2026, 10, 15))
    period = build_period
    period.save!

    assert_equal :behind, period.pace_for(exam, on: Date.new(2026, 10, 10))
    assert_nil period.pace_for(exam, on: Date.new(2026, 10, 20))
  end

  test "next_exam_for picks the final that covers the session and is still ahead" do
    course = @user.courses.create!(name: "Covered")
    path = course.learning_path
    path.update!(
      status: :ready,
      milestones: [ { "title" => "First", "minutes" => 10 }, { "title" => "Second", "minutes" => 10 } ]
    )
    first = path.study_sessions.create!(position: 0, topic: "First", minutes: 10)
    second = path.study_sessions.create!(position: 1, topic: "Second", minutes: 10)
    final = course.exams.create!(title: "Second final", date: Date.new(2026, 10, 12), positions: [ 1 ])
    period = build_period
    period.save!

    assert_equal final, period.next_exam_for(second, on: Date.new(2026, 10, 6))
    assert_nil period.next_exam_for(first, on: Date.new(2026, 10, 6))
    assert_nil period.next_exam_for(second, on: Date.new(2026, 10, 13))
  end

  test "exams_on and check_in_exams read the plan for their day" do
    course = @user.courses.create!(name: "Daily")
    exam = course.exams.create!(title: "Daily final", date: Date.new(2026, 10, 10))
    period = build_period
    period.save!

    assert_equal [ exam ], period.exams_on(Date.new(2026, 10, 10))
    assert_equal [ exam ], period.check_in_exams(on: Date.new(2026, 10, 11))
    assert_empty period.check_in_exams(on: Date.new(2026, 10, 10))

    exam.update!(check_in_dismissed_at: Time.current)
    assert_empty ExamPeriod.find(period.id).check_in_exams(on: Date.new(2026, 10, 11))

    exam.update!(outcome: "good")
    assert_empty ExamPeriod.find(period.id).check_in_exams(on: Date.new(2026, 10, 11))
    assert_empty ExamPeriod.find(period.id).exams_on(Date.new(2026, 10, 10))
  end

  test "setup_exam_for prefers the stored final and uses the canonical tie-breaker" do
    stored_course = @user.courses.create!(name: "Stored")
    stored = stored_course.exams.create!(title: "Stored final", date: Date.new(2026, 10, 9))
    stored_course.exams.create!(title: "Later exam", date: Date.new(2026, 10, 12))

    tied_course = @user.courses.create!(name: "Tied")
    tied_course.exams.create!(title: "Early", date: Date.new(2026, 10, 10))
    latest = tied_course.exams.create!(title: "Latest", date: Date.new(2026, 10, 10))

    period = build_period(final_exam_ids: [ stored.id ])
    period.save!

    assert_equal stored, period.setup_exam_for(stored_course)
    assert_equal latest, period.setup_exam_for(tied_course)
  end

  test "lifecycle writes clear cached exams on the same period instance" do
    course = @user.courses.create!(name: "Cached")
    exam = course.exams.create!(title: "Original", date: Date.new(2026, 10, 10))
    period = build_period(final_exam_ids: [ exam.id ])
    period.save!

    assert_equal [ exam ], period.exams_on(Date.new(2026, 10, 10))

    period.configure!(
      starts_on: Date.new(2026, 10, 5),
      ends_on: Date.new(2026, 10, 20),
      break_weeks: 1,
      daily_minutes: 120,
      finals: { course.id => { date: Date.new(2026, 10, 14), has_final: true } }
    )
    assert_empty period.exams_on(Date.new(2026, 10, 10))
    assert_equal [ exam ], period.exams_on(Date.new(2026, 10, 14))

    retake = course.exams.create!(title: "Retake", date: Date.new(2026, 10, 18), retake_of: exam)
    exam.update!(outcome: "rough")
    period.replace_final!(exam, with: retake)
    assert_equal [ retake ], period.exams_on(Date.new(2026, 10, 18))
  end

  private
    def build_period(attributes = {})
      @user.exam_periods.new({
        starts_on: Date.new(2026, 10, 5),
        ends_on: Date.new(2026, 10, 20),
        break_ends_on: Date.new(2026, 10, 27),
        daily_minutes: 120,
        paused_course_ids: []
      }.merge(attributes))
    end
end
