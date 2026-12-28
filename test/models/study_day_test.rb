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
    # scheduled_on is a planner input, so moving it into the past rebuilds now;
    # the refresh on StudyDay no longer needs an exists? safety net to catch it.
    assert_equal Date.new(2026, 10, 6), missed.reload.scheduled_on

    day = StudyDay.new(@user)

    assert_equal [completed.id, missed.id], day.sessions.map(&:id)
    assert_equal missed, day.path.next_session
    assert_equal day.today, day.path.next_session.scheduled_on
    assert_equal Date.new(2026, 10, 5), day.path.next_session.original_scheduled_on
    assert_equal 30, day.minutes
  end

  test "sessions preload only the path and course columns today's views read" do
    path = courses(:physics).create_learning_path!(status: :ready, milestones: [ { "title" => "Forces", "minutes" => 15, "sources" => [ "notes.txt" ] } ], source_notes: "wide notes", presentation_html: "<p>wide</p>")
    session = path.study_sessions.create!(position: 0, topic: "Forces", minutes: 15)
    session.update_columns(scheduled_on: Date.new(2026, 10, 6))
    @user.update_columns(schedule_refreshed_on: Date.new(2026, 10, 6))
    day = StudyDay.new(@user.reload)

    sql = []
    counter = ->(event) { sql << event.payload[:sql].to_s if event.payload[:name] != "SCHEMA" }
    loaded = nil
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { loaded = day.sessions }

    path_sql = sql.select { |query| query.include?(%(FROM "learning_paths")) }
    assert path_sql.any?, "expected a learning_paths query, ran: #{sql.inspect}"
    path_sql.each do |query|
      assert_no_match(/"learning_paths"\."(source_notes|presentation_html)"/, query)
      assert_includes query, %("learning_paths"."milestones")
    end
    assert_equal [ "notes.txt" ], loaded.first.sources
    assert_equal courses(:physics).name, loaded.first.course.name
    assert_equal courses(:physics).emoji, loaded.first.course.emoji
    assert_raises(ActiveModel::MissingAttributeError) { loaded.first.learning_path.presentation_html }
  end

  test "sessions reuse the path's already-loaded sessions with no study_sessions query" do
    path = courses(:physics).create_learning_path!(status: :ready, milestones: [ { "title" => "Forces", "minutes" => 15, "sources" => [ "notes.txt" ] } ])
    created = 3.times.map do |position|
      path.study_sessions.create!(position: position, topic: "Topic #{position}", minutes: 15 * (position + 1))
    end
    later = path.study_sessions.create!(position: 3, topic: "Later", minutes: 15)
    # Set dates last: each new session reschedules the unfinished ones.
    # Positions decide the order within the day, not creation/id order.
    created[0].update_columns(scheduled_on: Date.new(2026, 10, 6), position: 2)
    created[1].update_column(:scheduled_on, Date.new(2026, 10, 6))
    created[2].update_columns(scheduled_on: Date.new(2026, 10, 6), position: 0)
    later.update_column(:scheduled_on, Date.new(2026, 10, 7))
    @user.update_columns(schedule_refreshed_on: Date.new(2026, 10, 6))

    day = StudyDay.new(@user.reload)

    day.path.current # rendering the path loads all of its sessions first
    assert_not_nil day.path.sessions_for_day(day.today)

    # No oracle query before this block: an identical chronological select
    # would fill the query cache and hide a fallback query here.
    loaded = nil
    assert_queries_match(/FROM "study_sessions"/, count: 0) do
      loaded = day.sessions
      assert_equal 90, day.minutes
    end
    expected = @user.study_sessions.where(scheduled_on: day.today).chronological.map(&:id)
    assert_equal [ created[2].id, created[1].id, created[0].id ], expected
    assert_equal expected, loaded.map(&:id)
    assert_equal [ "notes.txt" ], loaded.find { |session| session.position == 0 }.sources
    assert_equal courses(:physics).name, loaded.first.course.name
    # Reuse must not disturb the path's own readers.
    assert_equal created[2].id, day.path.next_session.id
  end

  test "sessions fall back to their own query and load nothing extra when the path is not loaded" do
    path = courses(:physics).create_learning_path!(status: :ready)
    created = 2.times.map do |position|
      path.study_sessions.create!(position: position, topic: "Topic #{position}", minutes: 15)
    end
    # Set dates last: each new session reschedules the unfinished ones.
    created[0].update_columns(scheduled_on: Date.new(2026, 10, 6), position: 1)
    created[1].update_columns(scheduled_on: Date.new(2026, 10, 6), position: 0)
    @user.update_columns(schedule_refreshed_on: Date.new(2026, 10, 6))

    day = StudyDay.new(@user.reload)
    assert_nil day.path.sessions_for_day(day.today)

    assert_queries_match(/FROM "study_sessions"/, count: 1) do
      assert_equal [ created[1].id, created[0].id ], day.sessions.map(&:id)
    end
    assert_nil day.path.sessions_for_day(day.today), "the fallback must not load the path's sessions (e.g. :exam_day mode)"
    assert_equal 30, day.minutes
  end

  test "building its path refreshes the schedule only once" do
    path = courses(:physics).create_learning_path!(status: :ready)
    session = path.study_sessions.create!(position: 0, topic: "Forces", minutes: 15)
    session.update_columns(scheduled_on: Date.new(2026, 10, 6))
    @user.update_columns(schedule_refreshed_on: Date.new(2026, 10, 6))

    # In steady state refresh! runs no study_sessions check at all: past-due work
    # can only arise from the clock moving (the refreshed_on date check) or from a
    # scheduled_on write, which now invalidates the plan where it happens.
    session_queries = 0
    counter = lambda do |event|
      if event.payload[:sql].to_s.match?(/FROM "study_sessions"/) && event.payload[:name] != "SCHEMA"
        session_queries += 1
      end
    end
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") do
      StudyDay.new(@user.reload).path
    end

    assert_equal 0, session_queries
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

  test "blocked topics are reported without becoming the lesson to start" do
    @user.update!(study_minutes: 15)
    path = courses(:physics).create_learning_path!(status: :ready)
    blocked = path.study_sessions.create!(position: 0, topic: "Needs more time", minutes: 30)

    day = StudyDay.new(@user)

    assert_equal [blocked], day.conflicts
    assert_empty day.sessions
    assert_nil day.path.next_session
  end

  test "mode picks one Today layout" do
    assert_equal :welcome, StudyDay.new(users(:new_student)).mode

    assert_equal :semester, StudyDay.new(@user).mode

    start_period
    assert_equal :exam_period, StudyDay.new(@user).mode

    courses(:physics).exams.create!(title: "Physics final", date: Date.new(2026, 10, 6))
    assert_equal :exam_day, StudyDay.new(@user).mode

    travel_to Time.utc(2026, 10, 17, 12) do
      day = StudyDay.new(@user)
      assert_equal :break, day.mode
      assert day.clock.break?
    end
    travel_to Time.utc(2026, 10, 23, 12) do
      assert_equal :semester, StudyDay.new(@user).mode, "the day the semester resumes"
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
