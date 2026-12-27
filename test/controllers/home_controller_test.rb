require "test_helper"

class HomeControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:ada)
    sign_in_as @user
  end

  test "home shows preparing coursework and refreshes until lessons are ready" do
    travel_to Time.utc(2026, 10, 5, 12)
    course = courses(:physics)
    course.sync_learning_path!
    path = course.reload.learning_path

    get home_path
    assert_select 'turbo-frame#study-calendar[data-controller="refresh-frame"][data-refresh-frame-url-value]'
    assert_select "turbo-frame#study-calendar[src]", count: 0
    assert_select '[role="status"]', text: /Nova is preparing lessons for Physics/
    get home_path, headers: { "Turbo-Frame" => "study-calendar" }
    assert_select "turbo-frame#study-calendar[data-refresh-frame-url-value]", count: 0

    path.generate!
    get home_path, headers: { "Turbo-Frame" => "study-calendar" }
    assert_select 'turbo-frame#study-calendar[data-controller="refresh-frame"]', count: 0
    assert_select '[role="status"]', text: /Nova is preparing lessons/, count: 0
    assert_select '.path-now form[action*="study_sessions"]'
  end

  test "preparing coursework beyond the course preview still refreshes the study frame" do
    course = courses(:physics)
    course.create_learning_path!(material_ids: [materials(:physics_notes).id])
    4.times { |index| @user.courses.create!(name: "New course #{index}", created_at: course.created_at + (index + 1).minutes) }

    get home_path

    assert_select 'turbo-frame#study-calendar[data-controller="refresh-frame"][data-refresh-frame-url-value]'
    assert_select '[role="status"]', text: /Nova is preparing lessons for Physics/
  end

  test "unfinished topics show their original date after repeated daily rollovers" do
    @user.update!(study_timezone: "America/Argentina/Buenos_Aires", study_days: [1, 2, 3, 4, 5], study_minutes: 15)
    path = courses(:physics).create_learning_path!(status: :ready)
    session = path.study_sessions.create!(position: 0, topic: "Yesterday's topic", minutes: 15)
    session.assign_date!(Date.new(2026, 10, 5))

    [6, 7].each do |day|
      travel_to Time.utc(2026, 10, day, 12)
      get home_path
      assert_response :success
      assert_equal Date.new(2026, 10, day), session.reload.scheduled_on
      assert_select ".path-now h2", "Yesterday's topic"
      assert_select ".topic-origin", text: /Originally scheduled for Oct 5, 2026/
    end

    session.update!(completed_at: Time.current)
    travel_to Time.utc(2026, 10, 8, 12)
    get home_path
    assert_equal Date.new(2026, 10, 7), session.reload.scheduled_on
    assert_select ".path-now", count: 0
    assert_select ".path-node.is-done", text: /Yesterday's topic.*Yesterday/m
  end

  test "Today leaves out another student's work" do
    path = courses(:compilers).create_learning_path!(status: :ready)
    path.study_sessions.create!(topic: "Parsing secrets", position: 0, minutes: 15, completed_at: Time.current)
    path.study_sessions.create!(topic: "Lexing secrets", position: 1, minutes: 15)

    get home_path

    assert_not_includes response.body, "secrets"
    assert_select ".path-now, .path-node", count: 0
  end

  test "exam period tiles reuse the rendered path sessions with no per-exam study_sessions query" do
    travel_to Time.utc(2026, 10, 10, 12) do
      @user.update!(study_timezone: "UTC")
      create_exam_course
      start_exam_period

      sqls = []
      callback = ->(_name, _start, _finish, _id, payload) { sqls << payload[:sql].to_s }
      ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { get home_path }

      assert_response :success
      assert_select ".exam-tile", count: 1
      assert_select ".exam-tile", text: /6 of 8 topics covered/
      exam_session_queries = sqls.select { |sql| sql.include?(%(SELECT "study_sessions"."id", "study_sessions"."position", "study_sessions"."scheduled_on", "study_sessions"."completed_at")) }
      assert_empty exam_session_queries, "expected no per-exam session queries, ran: #{exam_session_queries.inspect}"
    end
  end

  test "exam period today tile reuses the rendered path sessions with no study_sessions query for today" do
    travel_to Time.utc(2026, 10, 10, 12) do
      @user.update!(study_timezone: "UTC")
      course = @user.courses.create!(name: "Computer Science", emoji: "💻")
      path = course.learning_path
      path.update!(status: :ready)
      today_sessions = 3.times.map do |position|
        path.study_sessions.create!(position: position, topic: "Today #{position}", minutes: 30)
      end
      tomorrow = path.study_sessions.create!(position: 3, topic: "Tomorrow", minutes: 30)
      course.exams.create!(title: "Computer Science final", date: Date.new(2026, 10, 13))
      start_exam_period
      # Set dates last: each new session (and the exam period) reschedules the unfinished ones.
      today_sessions.each { |session| session.update_column(:scheduled_on, Date.new(2026, 10, 10)) }
      tomorrow.update_column(:scheduled_on, Date.new(2026, 10, 11))
      @user.update_columns(schedule_refreshed_on: Date.new(2026, 10, 10))

      queries = []
      callback = ->(_name, _start, _finish, _id, payload) { queries << [ payload[:sql].to_s, Array(payload[:binds]).map { |bind| bind.respond_to?(:value) ? bind.value : bind } ] }
      ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { get home_path }

      assert_response :success
      assert_select ".exam-study", text: /3 lessons · of 2h a day/
      assert_select ".exam-study strong", text: "1.5h"
      # StudyDay's fallback is the single-day chronological select for today
      # (scheduled_on bound to today, ordered chronologically); the rendered
      # path already loaded those sessions, so it must not run.
      today_queries = queries.select do |sql, binds|
        sql.include?(%(FROM "study_sessions")) && sql.match?(/"study_sessions"\."scheduled_on" = \?/) &&
          sql.include?(%(ORDER BY "study_sessions"."scheduled_on")) && binds.include?(Date.new(2026, 10, 10))
      end
      assert_empty today_queries, "expected no StudyDay sessions query for today, ran: #{today_queries.inspect}"
    end
  end

  test "the wrap-up survives deleting the last course during the break" do
    travel_to Time.utc(2026, 10, 20, 12)
    create_exam_course
    start_exam_period
    @user.courses.destroy_all

    get home_path

    assert_select ".break-stats", count: 1
    assert_select ".break-new-semester", count: 1
    assert_select ".course-welcome", count: 0
  end

  private
    def create_exam_course
      course = @user.courses.create!(name: "Computer Science", emoji: "💻")
      path = course.learning_path
      path.update!(status: :ready)
      sessions = 8.times.map do |position|
        path.study_sessions.create!(position: position, topic: "Topic #{position}", minutes: 30)
      end
      course.exams.create!(title: "Computer Science final", date: Date.new(2026, 10, 13))
      sessions.first(6).each_with_index do |session, index|
        session.update_columns(
          completed_at: Time.utc(2026, 10, 5, 12) + index.minutes,
          scheduled_on: Date.new(2026, 10, 5) + (index % 2)
        )
      end
      course
    end

    def start_exam_period(paused_course_ids: [], daily_minutes: 120, ends_on: Date.new(2026, 10, 14), break_ends_on: Date.new(2026, 10, 21))
      @user.exam_periods.create!(
        starts_on: Date.new(2026, 10, 5),
        ends_on: ends_on,
        break_ends_on: break_ends_on,
        daily_minutes: daily_minutes,
        paused_course_ids: paused_course_ids
      )
    end
end
