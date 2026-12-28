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

  test "sessions preload only the path and course columns the path views read" do
    @plan.update!(milestones: [ { "title" => "Forces", "minutes" => 15, "sources" => [ "notes.txt" ] } ], source_notes: "wide notes", presentation_html: "<p>wide</p>")
    add_session("Forces", on: 6)

    sql = []
    counter = ->(event) { sql << event.payload[:sql].to_s if event.payload[:name] != "SCHEMA" }
    path = nil
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") do
      path = StudyPath.new(@user, refresh: false)
      path.current
    end

    path_sql = sql.select { |query| query.include?(%(FROM "learning_paths")) }
    assert path_sql.any?, "expected a learning_paths query, ran: #{sql.inspect}"
    path_sql.each do |query|
      assert_no_match(/"learning_paths"\."(source_notes|presentation_html)"/, query)
      assert_includes query, %("learning_paths"."milestones")
    end
    session = path.current.first
    assert_equal [ "notes.txt" ], session.sources
    assert_equal @course.name, session.course.name
    assert_equal @course.emoji, session.course.emoji
    assert_raises(ActiveModel::MissingAttributeError) { session.learning_path.source_notes }
  end

  test "injected sessions run no study_sessions query in steady state" do
    @plan.update!(milestones: [ { "title" => "Today", "minutes" => 15, "sources" => [ "notes.txt" ] } ])
    @user.update_columns(schedule_refreshed_on: Date.new(2026, 10, 6))
    session = add_session("Today", on: 6)
    injected = @plan.study_sessions.includes(:lesson_card).load
    path = nil

    assert_queries_match(/FROM "study_sessions"/, count: 0) do
      path = StudyPath.new(@user, course: @course, sessions: injected)
      path.current
      path.unplaced
    end

    assert_equal [ session.id ], path.current.map(&:id)
    assert_equal @course.name, path.current.first.course.name
    assert_equal [ "notes.txt" ], path.current.first.sources
  end

  test "injected exams run no exams query, exclude past exams, and install the course" do
    past = @course.exams.create!(title: "Past", date: Date.new(2026, 10, 5))
    today_exam = @course.exams.create!(title: "Today", date: Date.new(2026, 10, 6))
    future = @course.exams.create!(title: "Final", date: Date.new(2026, 10, 20))
    injected = @course.exams.order(:date, :id).to_a
    path = nil

    assert_queries_match(/FROM "exams"/, count: 0) do
      path = StudyPath.new(@user, course: @course, exams: injected, refresh: false)
      path.days
      path.exams_today
    end

    assert_equal [ today_exam ], path.exams_today
    assert_equal [ Date.new(2026, 10, 20) ], path.days.map(&:date)
    assert_equal [ [ future ] ], path.days.map(&:exams)
    assert_equal [ past.id, today_exam.id, future.id ], injected.map(&:id)
    injected_future = injected.find { |exam| exam.id == future.id }
    assert_same @course, injected_future.course
    assert_equal @course.name, injected_future.course.name
  end

  test "injected exams are ignored without a course, so the home path still queries" do
    @course.exams.create!(title: "Final", date: Date.new(2026, 10, 20))
    path = StudyPath.new(@user, exams: [], refresh: false)

    assert_queries_match(/FROM "exams"/, count: 1) do
      assert_equal [ Date.new(2026, 10, 20) ], path.days.flat_map(&:exams).map(&:date)
    end
  end

  test "injected sessions loaded before a first-of-day refresh display the refreshed dates" do
    @user.update!(study_minutes: 60, study_days: [ 0, 1, 2, 3, 4, 5, 6 ])
    missed = add_session("Missed", on: 5)
    @user.update_columns(schedule_refreshed_on: Date.new(2026, 10, 5))
    injected = @plan.study_sessions.includes(:lesson_card).load

    path = StudyPath.new(@user.reload, course: @course, sessions: injected)

    assert_equal Date.new(2026, 10, 5), injected.find { |s| s.id == missed.id }.scheduled_on
    assert_equal [ missed.id ], path.current.map(&:id)
    assert_equal Date.new(2026, 10, 6), missed.reload.scheduled_on
  end

  test "sessions_for_path returns only that path's loaded sessions" do
    mine = add_session("Mine", on: 6)
    other_course = @user.courses.create!(name: "History")
    other_path = other_course.learning_path || other_course.create_learning_path!(status: :ready)
    other = other_path.study_sessions.create!(topic: "Rome", position: 0, minutes: 15)

    path = StudyPath.new(@user, refresh: false)

    assert_equal [ mine ], path.sessions_for_path(@plan.id)
    assert_equal [ other ], path.sessions_for_path(other_path.id)
    assert_empty path.sessions_for_path(0)
  end

  test "sessions_for_day loads nothing until loaded, then returns the day in chronological order" do
    first_created = @plan.study_sessions.create!(topic: "First created", position: 0, minutes: 15)
    second_created = @plan.study_sessions.create!(topic: "Second created", position: 1, minutes: 15)
    third_created = @plan.study_sessions.create!(topic: "Third created", position: 2, minutes: 15, completed_at: Time.utc(2026, 10, 6, 9))
    tomorrow = @plan.study_sessions.create!(topic: "Tomorrow", position: 3, minutes: 15)
    # Set dates last: each new session reschedules the unfinished ones.
    # Positions decide the order within the day, not creation/id order.
    first_created.update_columns(scheduled_on: Date.new(2026, 10, 6), position: 2)
    second_created.update_columns(scheduled_on: Date.new(2026, 10, 6), position: 0)
    third_created.update_columns(scheduled_on: Date.new(2026, 10, 6), position: 1)
    tomorrow.update_column(:scheduled_on, Date.new(2026, 10, 7))

    path = StudyPath.new(@user, refresh: false)
    assert_nil path.sessions_for_day(Date.new(2026, 10, 6))
    assert_nil path.sessions_for_day(Date.new(2026, 10, 6)), "must not force a load when the path was not rendered (e.g. :exam_day mode)"

    path.current # rendering the path loads sessions
    assert_not_nil path.sessions_for_day(Date.new(2026, 10, 8))

    expected = @user.study_sessions.where(scheduled_on: Date.new(2026, 10, 6)).chronological.map(&:id)
    assert_equal [ second_created.id, third_created.id, first_created.id ], expected
    assert_equal expected, path.sessions_for_day(Date.new(2026, 10, 6)).map(&:id)
    assert_equal [], path.sessions_for_day(Date.new(2026, 10, 8))
    assert_not_includes path.sessions_for_day(Date.new(2026, 10, 6)).map(&:id), tomorrow.id

    # The returned array is a copy: mutating it leaves the loaded sessions intact.
    path.sessions_for_day(Date.new(2026, 10, 6)).clear
    assert_equal expected, path.sessions_for_day(Date.new(2026, 10, 6)).map(&:id)
    assert_equal expected, @user.study_sessions.where(scheduled_on: Date.new(2026, 10, 6)).chronological.map(&:id)
  end

  test "a standalone path refreshes a stale schedule, unless refresh is skipped" do
    @user.update!(study_minutes: 60, study_days: [ 0, 1, 2, 3, 4, 5, 6 ])
    missed = add_session("Missed", on: 5)
    @user.update_columns(schedule_refreshed_on: Date.new(2026, 10, 5))

    StudyPath.new(@user.reload, refresh: false)
    assert_equal Date.new(2026, 10, 5), missed.reload.scheduled_on

    StudyPath.new(@user.reload)
    assert_equal Date.new(2026, 10, 6), missed.reload.scheduled_on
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

  test "a course path holds that course alone and never another student's lessons" do
    mine = add_session("Mine", on: 6)
    other = @user.courses.create!(name: "History")
    history = (other.learning_path || other.create_learning_path!).study_sessions.create!(topic: "Rome", position: 0, minutes: 15)
    (courses(:compilers).learning_path || courses(:compilers).create_learning_path!).study_sessions.create!(topic: "Secret", position: 0, minutes: 15)
    [ mine, history ].each { |session| session.update_column(:scheduled_on, Date.new(2026, 10, 6)) }

    assert_equal [ mine, history ].sort_by(&:id), StudyPath.new(@user).current.sort_by(&:id)
    assert_equal [ mine ], StudyPath.new(@user, course: @course).current
  end

  test "a finished lesson whose latest ready answer missed the idea needs another look" do
    session, lesson = finished_lesson("Still shaky")
    answer(lesson, "needs_practice")

    assert StudyPath.new(@user, refresh: false).needs_another_look?(session)
  end

  test "a finished lesson answered correctly last does not need another look" do
    session, lesson = finished_lesson("Recovered")
    answer(lesson, "needs_practice")
    answer(lesson, "correct")

    assert_not StudyPath.new(@user, refresh: false).needs_another_look?(session)
  end

  test "a finished lesson missed last needs another look even when it was correct before" do
    session, lesson = finished_lesson("Slipped")
    answer(lesson, "correct")
    answer(lesson, "needs_practice")

    assert StudyPath.new(@user, refresh: false).needs_another_look?(session)
  end

  test "a non-ready latest attempt does not mask an earlier shaky ready answer" do
    session, lesson = finished_lesson("Pending masks nothing")
    answer(lesson, "needs_practice")
    pending = lesson.attempts.create!(lesson_revision: lesson.current_revision, exercise_index: 0, response_text: "Gravity", submission_token: SecureRandom.uuid)
    generating = lesson.attempts.create!(lesson_revision: lesson.current_revision, exercise_index: 0, response_text: "Gravity", submission_token: SecureRandom.uuid)
    generating.update_columns(status: "generating")
    assert pending.pending?
    assert generating.reload.generating?

    assert StudyPath.new(@user, refresh: false).needs_another_look?(session)
  end

  test "lessons finished today or not finished at all are never shaky" do
    today_session, today_lesson = finished_lesson("Done today", completed_at: Time.current)
    answer(today_lesson, "needs_practice")
    open_lesson = create_ready_lesson(@course, topic: "Still open", exercises: exercises)
    answer(open_lesson, "needs_practice")

    path = StudyPath.new(@user, refresh: false)

    assert_not path.finished.include?(today_session)
    assert_not path.needs_another_look?(today_session)
    assert_not path.needs_another_look?(open_lesson.study_session)
  end

  test "one shaky exercise among two is enough to need another look" do
    session, lesson = finished_lesson("One of two")
    answer(lesson, "correct", exercise_index: 0)
    answer(lesson, "needs_practice", exercise_index: 1)

    assert StudyPath.new(@user, refresh: false).needs_another_look?(session)
  end

  test "with equal timestamps the highest attempt id is the latest answer" do
    recovered_session, recovered_lesson = finished_lesson("Same time recovered")
    shaky_session, shaky_lesson = finished_lesson("Same time shaky")
    same_time = Time.utc(2026, 10, 2, 12)

    [ answer(recovered_lesson, "needs_practice"), answer(recovered_lesson, "correct") ].each { |attempt| attempt.update_columns(created_at: same_time) }
    [ answer(shaky_lesson, "correct"), answer(shaky_lesson, "needs_practice") ].each { |attempt| attempt.update_columns(created_at: same_time) }

    path = StudyPath.new(@user, refresh: false)

    assert_not path.needs_another_look?(recovered_session)
    assert path.needs_another_look?(shaky_session)
  end

  test "sessions_for_exam_if_loaded loads nothing until the path sessions are loaded, then exams query nothing" do
    @plan.update!(milestones: [ { "title" => "Done", "minutes" => 15 }, { "title" => "Todo", "minutes" => 15 } ])
    done = add_session("Done", on: 5, completed_at: Time.utc(2026, 10, 5, 12))
    todo = add_session("Todo", on: 6)
    other_course = @user.courses.create!(name: "Chemistry")
    other_plan = other_course.learning_path || other_course.create_learning_path!(status: :ready)
    other_plan.update!(status: :ready)
    other_plan.study_sessions.create!(topic: "Atoms", position: 0, minutes: 15)
    empty_course = @user.courses.create!(name: "Empty")
    exam = @course.exams.create!(title: "Final", date: Date.new(2026, 10, 20), positions: [ done.position, todo.position ])
    other_exam = other_course.exams.create!(title: "Chem final", date: Date.new(2026, 10, 20))
    empty_exam = empty_course.exams.create!(title: "Empty final", date: Date.new(2026, 10, 20))

    path = StudyPath.new(@user, refresh: false)
    assert_nil path.sessions_for_exam_if_loaded(exam)
    assert_nil path.sessions_for_exam_if_loaded(exam), "must not force a load when the path was not rendered (e.g. :exam_day mode)"
    assert_queries_match(/FROM "study_sessions"/, count: 1) do
      assert_equal 2, exam.topics_total
    end

    path.finished # rendering the path loads sessions; finished is the partial's first read
    assert_not_nil path.sessions_for_exam_if_loaded(exam)

    assert_queries_match(/FROM "study_sessions"/, count: 0) do
      assert_equal 2, exam.topics_total(sessions: path.sessions_for_exam_if_loaded(exam))
      assert_equal 1, exam.topics_done(sessions: path.sessions_for_exam_if_loaded(exam))
      assert_equal 1, other_exam.topics_total(sessions: path.sessions_for_exam_if_loaded(other_exam))
      assert_equal 0, other_exam.topics_done(sessions: path.sessions_for_exam_if_loaded(other_exam))
      assert_equal 0, empty_exam.topics_total(sessions: path.sessions_for_exam_if_loaded(empty_exam))
    end
  end

  private
    def exercises
      [ { "question" => "What pulls?", "answer" => "Gravity." }, { "question" => "What orbits?", "answer" => "the Moon." } ]
    end

    def finished_lesson(topic, completed_at: Time.utc(2026, 10, 1, 12))
      lesson = create_ready_lesson(@course, topic: topic, exercises: exercises)
      lesson.study_session.update_column(:completed_at, completed_at)
      [ lesson.study_session, lesson ]
    end

    def add_session(topic, on:, completed_at: nil)
      position = (@plan.study_sessions.maximum(:position) || -1) + 1
      @plan.study_sessions.create!(topic: topic, position: position, minutes: 15, completed_at: completed_at)
        .tap { |session| session.update_column(:scheduled_on, Date.new(2026, 10, on)) }
    end

    def answer(lesson, outcome, exercise_index: 0)
      lesson.attempts.create!(lesson_revision: lesson.current_revision, exercise_index: exercise_index, response_text: "Gravity", submission_token: SecureRandom.uuid)
        .tap { |attempt| attempt.update_columns(status: "ready", outcome: outcome, feedback: "Noted.") }
    end
end
