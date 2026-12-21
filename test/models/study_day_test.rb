require "test_helper"

class StudyDayTest < ActiveSupport::TestCase
  setup do
    @user = users(:ada)
    @user.update!(study_timezone: "America/Argentina/Buenos_Aires", study_days: [0, 1, 2, 3, 4, 5, 6], study_minutes: 60)
    travel_to Time.utc(2026, 10, 6, 12)
  end

  test "refresh rolls missed work forward before choosing the next unfinished topic" do
    path = courses(:physics).create_learning_path!(status: :ready)
    completed = path.study_sessions.create!(position: 0, topic: "Already studied", minutes: 15, completed_at: Time.current, scheduled_on: Date.new(2026, 10, 6))
    missed = path.study_sessions.create!(position: 1, topic: "Pick up here", minutes: 15)
    missed.assign_date!(Date.new(2026, 10, 5))

    day = StudyDay.new(@user)

    assert_equal [completed.id, missed.id], day.sessions.map(&:id)
    assert_equal missed, day.recommended_session
    assert_equal day.today, day.recommended_session.scheduled_on
    assert_equal Date.new(2026, 10, 5), day.recommended_session.original_scheduled_on
    assert_equal 30, day.minutes
  end

  test "a selected day changes the plan but the week still starts at local today" do
    travel_to Time.utc(2027, 1, 1, 1)
    path = courses(:physics).create_learning_path!(status: :ready)
    session = path.study_sessions.create!(position: 0, topic: "Tomorrow", minutes: 15, not_before: Date.new(2027, 1, 1))

    day = StudyDay.new(@user, date: "2027-01-01")

    assert_equal Date.new(2026, 12, 31), day.today
    assert_equal Date.new(2027, 1, 1), day.date
    assert_equal (Date.new(2026, 12, 31)..Date.new(2027, 1, 6)).to_a, day.week
    assert_equal session, day.recommended_session
    assert_equal 15, day.minutes
  end

  test "missing or invalid dates fall back to local today" do
    [nil, "", "invalid", "2026-02-30", ["2026-10-07"], {}].each do |date|
      day = StudyDay.new(@user, date: date)

      assert_equal day.today, day.date, date.inspect
    end
  end

  test "a day away from today has no lessons and nothing left" do
    travel_to Time.utc(2027, 1, 1, 1)
    path = courses(:physics).create_learning_path!(status: :ready)
    path.study_sessions.create!(position: 0, topic: "Completed", minutes: 15, completed_at: Time.current)

    day = StudyDay.new(@user, date: "2027-01-10")

    assert_empty day.sessions
    assert_nil day.recommended_session
    assert_equal 0, day.minutes
    assert_equal 0, day.minutes_left
  end

  test "minutes left counts only today's unfinished lessons" do
    path = courses(:physics).create_learning_path!(status: :ready)
    path.study_sessions.create!(position: 0, topic: "Done", minutes: 15, completed_at: Time.current, scheduled_on: Date.new(2026, 10, 6))
    path.study_sessions.create!(position: 1, topic: "Open", minutes: 20)

    day = StudyDay.new(@user)

    assert_equal 35, day.minutes
    assert_equal 20, day.minutes_left
  end

  test "week minutes done counts lessons finished since Monday in the student's time zone" do
    path = courses(:physics).create_learning_path!(status: :ready)
    path.study_sessions.create!(position: 0, topic: "Sunday night", minutes: 10, completed_at: Time.utc(2026, 10, 5, 2), scheduled_on: Date.new(2026, 10, 4))
    path.study_sessions.create!(position: 1, topic: "Monday", minutes: 15, completed_at: Time.utc(2026, 10, 5, 4), scheduled_on: Date.new(2026, 10, 5))
    path.study_sessions.create!(position: 2, topic: "Today", minutes: 20, completed_at: Time.current, scheduled_on: Date.new(2026, 10, 6))
    path.study_sessions.create!(position: 3, topic: "Open", minutes: 25, scheduled_on: Date.new(2026, 10, 6))

    day = StudyDay.new(@user)

    assert_equal 35, day.week_minutes_done
    assert_equal 20, day.minutes_done
  end

  test "fortnight marks two calendar weeks with planned, done and exam days" do
    path = courses(:physics).create_learning_path!(status: :ready)
    exam = courses(:physics).exams.create!(title: "Quiz", date: Date.new(2026, 10, 16))
    courses(:compilers).exams.create!(title: "Someone else's quiz", date: Date.new(2026, 10, 15))
    # Set dates last: each new session reschedules the unfinished ones.
    sessions = [["Done", Time.current], ["Half done", Time.current], ["Open", nil], ["Too late", nil]].each_with_index.map do |(topic, completed_at), index|
      path.study_sessions.create!(position: index, topic: topic, minutes: 15, completed_at: completed_at)
    end
    sessions.zip([5, 7, 7, 19]).each { |session, day| session.update_column(:scheduled_on, Date.new(2026, 10, day)) }

    days = StudyDay.new(@user).fortnight.index_by(&:date)

    assert_equal 14, days.size
    assert_equal [Date.new(2026, 10, 5), Date.new(2026, 10, 18)], [days.keys.first, days.keys.last]
    assert_equal :done, days[Date.new(2026, 10, 5)].status
    assert_equal :planned, days[Date.new(2026, 10, 7)].status
    assert_nil days[Date.new(2026, 10, 6)].status
    assert_equal exam, days[Date.new(2026, 10, 16)].exam
    assert_nil days[Date.new(2026, 10, 15)].exam
  end

  test "preparation includes older courses outside the four displayed courses" do
    older = courses(:physics)
    older.create_learning_path!(material_ids: [materials(:physics_notes).id])
    4.times { |index| @user.courses.create!(name: "New course #{index}", created_at: older.created_at + (index + 1).minutes) }

    day = StudyDay.new(@user)

    assert_equal 4, day.courses.size
    assert_not_includes day.courses, older
    assert_equal [older], day.preparing_courses
    assert day.preparing?
  end

  test "blocked topics are reported without becoming the daily recommendation" do
    @user.update!(study_minutes: 15)
    path = courses(:physics).create_learning_path!(status: :ready)
    blocked = path.study_sessions.create!(position: 0, topic: "Needs more time", minutes: 30)

    day = StudyDay.new(@user)

    assert_equal [blocked], day.conflicts
    assert_empty day.sessions
    assert_nil day.recommended_session
  end

  test "next actions offer upcoming learning only once today is finished" do
    @user.update!(study_minutes: 15)
    path = courses(:physics).create_learning_path!(status: :ready)
    today = path.study_sessions.create!(position: 0, topic: "Today", minutes: 15)
    tomorrow = path.study_sessions.create!(position: 1, topic: "Tomorrow", minutes: 15)

    assert_not_includes StudyDay.new(@user).next_actions.map(&:session), tomorrow

    today.update!(completed_at: Time.current)
    tomorrow.update!(not_before: Date.new(2026, 10, 7))

    action = StudyDay.new(@user).next_actions.first
    assert_equal [:get_ahead, tomorrow], [action.kind, action.session]
  end

  test "next actions leave spaced reviews on their planned day and offer practice" do
    path = courses(:physics).create_learning_path!(status: :ready)
    path.study_sessions.create!(position: 0, topic: "Review", minutes: 10, purpose: "review", not_before: Date.new(2026, 10, 8))
    practice = path.study_sessions.create!(position: 1, topic: "Practice", minutes: 15, purpose: "practice", not_before: Date.new(2026, 10, 9))

    actions = StudyDay.new(@user).next_actions.select(&:session)

    assert_equal [[:practice, practice]], actions.map { |action| [action.kind, action.session] }
  end

  test "next actions suggest missing setup without repeating the Next exam prompt" do
    courses(:physics).create_learning_path!(status: :ready).study_sessions.create!(position: 0, topic: "Today", minutes: 15)
    empty = @user.courses.create!(name: "Chemistry", created_at: courses(:physics).created_at + 1.minute)

    actions = StudyDay.new(@user).next_actions.map { |action| [action.kind, action.course] }
    assert_includes actions, [:add_coursework, empty]
    assert_not_includes actions, [:add_coursework, courses(:physics)]
    assert_not_includes actions, [:add_exam, empty]
    assert_includes actions, [:add_exam, courses(:physics)]
    assert_operator actions.size, :<=, StudyDay::NEXT_ACTIONS_LIMIT

    courses(:physics).exams.create!(title: "Midterm", date: Date.new(2026, 10, 20))
    actions = StudyDay.new(@user).next_actions.map { |action| [action.kind, action.course] }
    assert_not_includes actions, [:add_exam, courses(:physics)]
    assert_includes actions, [:add_exam, empty]
  end

  test "an empty day points to the next lesson, else to a course without coursework, and leaves it out of next actions" do
    empty = @user.courses.create!(name: "Chemistry", created_at: courses(:physics).created_at + 1.minute)

    day = StudyDay.new(@user)
    assert_equal [:add_coursework, empty, nil], day.rest_focus.to_h.values_at(:kind, :course, :session)
    assert_not_includes day.next_actions.map { |action| [action.kind, action.course] }, [:add_coursework, empty]

    later = courses(:physics).create_learning_path!(status: :ready)
      .study_sessions.create!(position: 0, topic: "Later", minutes: 15, not_before: Date.new(2026, 10, 9))
    day = StudyDay.new(@user)
    assert_equal [:next_lesson, later], day.rest_focus.to_h.values_at(:kind, :session)
    assert_not_includes day.next_actions.map(&:session), later
    assert_includes day.next_actions.map { |action| [action.kind, action.course] }, [:add_coursework, empty]

    assert_nil StudyDay.new(@user, date: "2026-10-09").rest_focus
  end

  test "a finished course asks for newer coursework and only setup actions are dismissible" do
    path = courses(:physics).create_learning_path!(status: :ready)
    path.study_sessions.create!(position: 0, topic: "First", minutes: 15, completed_at: Time.current)
    second = path.study_sessions.create!(position: 1, topic: "Second", minutes: 15)

    assert_not_includes StudyDay.new(@user).next_actions.map(&:kind), :more_coursework

    second.update!(completed_at: 1.minute.from_now)
    day = StudyDay.new(@user)
    more = day.next_actions.find { |action| action.kind == :more_coursework }
    assert_not_nil more
    assert_predicate more, :dismissible?
  end

  test "next actions prioritize plan errors, missing coursework, finished plans, and setup across courses" do
    path = courses(:physics).create_learning_path!(status: :ready)
    path.study_sessions.create!(position: 0, topic: "Done", minutes: 15, completed_at: Time.current)
    path.study_sessions.create!(position: 1, topic: "Open", minutes: 15)

    finished = @user.courses.create!(name: "Finished", created_at: courses(:physics).created_at + 1.minute)
    finished_path = finished.learning_path || finished.create_learning_path!
    finished_path.update!(status: :ready)
    finished_path.study_sessions.create!(position: 0, topic: "Done", minutes: 15, completed_at: Time.current)

    errored = @user.courses.create!(name: "Errored", created_at: courses(:physics).created_at + 2.minutes)
    (errored.learning_path || errored.create_learning_path!).update!(status: :error)

    empty = @user.courses.create!(name: "Empty", created_at: courses(:physics).created_at + 3.minutes)

    day = StudyDay.new(@user)
    actions = day.next_actions

    assert_equal [
      [ :plan_error, errored ],
      [ :add_coursework, empty ],
      [ :more_coursework, finished ]
    ], actions.first(3).map { |action| [ action.kind, action.course ] }
    assert_not actions.first.dismissible?
    assert actions.second.dismissible?
  end

  test "dismissed setup rows hide for a week without hiding plan errors" do
    errored = @user.courses.create!(name: "Errored", created_at: courses(:physics).created_at + 1.minute)
    (errored.learning_path || errored.create_learning_path!).update!(status: :error)
    @user.dismissals.create!(course: errored, kind: "add_class_times", resumes_on: Date.new(2026, 10, 13))

    day = StudyDay.new(@user)
    actions = day.next_actions.map { |action| [ action.kind, action.course ] }

    assert_includes actions, [ :plan_error, errored ]
    assert_not_includes actions, [ :add_class_times, errored ]
    assert_equal [ [ :add_class_times, errored ] ], day.dismissed_next_actions.map { |action| [ action.kind, action.course ] }

    travel_to Time.utc(2026, 10, 13, 12)
    actions = StudyDay.new(@user).next_actions.map { |action| [ action.kind, action.course ] }
    assert_includes actions, [ :add_class_times, errored ]
  end

  test "dismissing setup leaves study rows and the next-class prompt alone" do
    path = courses(:physics).create_learning_path!(status: :ready)
    today = path.study_sessions.create!(position: 0, topic: "Today", minutes: 15)
    ahead = path.study_sessions.create!(position: 1, topic: "Tomorrow", minutes: 15)
    today.update!(completed_at: Time.current)
    ahead.update!(not_before: Date.new(2026, 10, 7))
    @user.dismissals.create!(course: courses(:physics), kind: "add_class_times", resumes_on: Date.new(2026, 10, 13))

    day = StudyDay.new(@user)

    assert_equal [ :get_ahead, ahead ], day.next_actions.first.to_h.values_at(:kind, :session)
    assert_nil day.class_times_prompt
  end

  test "recall is absent until a completed lesson has questions" do
    lesson = create_ready_lesson(topic: "Forces", exercises: [])
    lesson.study_session.update!(completed_at: Time.current)
    assert_nil StudyDay.new(@user).recall
  end

  test "the reward waits for today's last lesson and counts the week" do
    today = Date.new(2026, 10, 6)
    path = courses(:physics).create_learning_path!(status: :ready)
    earlier = path.study_sessions.create!(position: 0, topic: "Earlier", minutes: 10, completed_at: Time.current)
    earlier.update_column(:scheduled_on, today - 1)
    first = path.study_sessions.create!(position: 1, topic: "First", minutes: 15)
    first.update_column(:scheduled_on, today)
    second = path.study_sessions.create!(position: 2, topic: "Second", minutes: 20)
    second.update_column(:scheduled_on, today)

    assert_nil StudyDay.new(@user).reward

    first.update!(completed_at: Time.current)
    assert_nil StudyDay.new(@user).reward

    second.update!(completed_at: Time.current)
    reward = StudyDay.new(@user).reward

    assert_equal 2, reward.lessons
    assert_equal 35, reward.minutes
    assert_equal 120, reward.xp
    assert_equal [ today - 1, today ], reward.studied_on.sort
    assert_equal (today.beginning_of_week..(today.beginning_of_week + 6)).to_a, reward.week
  end

  test "exam_day_exams leaves out paused and answered finals" do
    visible = @user.courses.create!(name: "Visible")
    paused = @user.courses.create!(name: "Paused")
    answered = @user.courses.create!(name: "Answered")
    visible_exam = visible.exams.create!(title: "Visible final", date: Date.new(2026, 10, 6))
    paused.exams.create!(title: "Paused final", date: Date.new(2026, 10, 6))
    answered.exams.create!(title: "Answered final", date: Date.new(2026, 10, 6), outcome: "good")
    start_period(paused_course_ids: [ paused.id ])

    assert_equal [ visible_exam ], StudyDay.new(@user).exam_day_exams
  end

  test "exam_check_ins leaves out paused courses and answered or dismissed finals" do
    visible = @user.courses.create!(name: "Visible")
    paused = @user.courses.create!(name: "Paused")
    answered = @user.courses.create!(name: "Answered")
    dismissed = @user.courses.create!(name: "Dismissed")
    visible_exam = visible.exams.create!(title: "Visible final", date: Date.new(2026, 10, 5))
    paused.exams.create!(title: "Paused final", date: Date.new(2026, 10, 5))
    answered.exams.create!(title: "Answered final", date: Date.new(2026, 10, 5), outcome: "okay")
    dismissed.exams.create!(title: "Dismissed final", date: Date.new(2026, 10, 5), check_in_dismissed_at: Time.current)
    start_period(paused_course_ids: [ paused.id ])

    assert_equal [ visible_exam ], StudyDay.new(@user).exam_check_ins
  end

  test "mode picks one Today layout for the selected day" do
    assert_equal :welcome, StudyDay.new(users(:new_student)).mode

    assert_equal :semester, StudyDay.new(@user).mode

    start_period
    assert_equal :exam_period, StudyDay.new(@user).mode
    assert_equal :semester, StudyDay.new(@user, date: "2026-10-07").mode, "another day keeps the semester desk"

    courses(:physics).exams.create!(title: "Physics final", date: Date.new(2026, 10, 6))
    assert_equal :exam_day, StudyDay.new(@user).mode

    travel_to Time.utc(2026, 10, 17, 12) do
      day = StudyDay.new(@user)
      assert_equal :break, day.mode
      assert day.clock.break?
      assert_equal :semester, StudyDay.new(@user, date: "2026-10-23").mode, "the day the semester resumes"
    end
  end

  test "next class skips an exam period that starts before the class" do
    course = courses(:physics)
    course.update!(class_days: [ 3 ], class_time: "10:00") # Wednesdays
    assert_equal course, StudyDay.new(@user).next_class&.first

    start_period(starts_on: Date.new(2026, 10, 7))
    assert_nil StudyDay.new(@user).next_class
  end

  private
    def start_period(attributes = {})
      @user.exam_periods.create!({
        starts_on: Date.new(2026, 10, 5), ends_on: Date.new(2026, 10, 16),
        break_ends_on: Date.new(2026, 10, 23), daily_minutes: 120, paused_course_ids: []
      }.merge(attributes))
    end
end
