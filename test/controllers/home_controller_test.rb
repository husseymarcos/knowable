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
    assert_select '.desk-lesson form[action*="study_sessions"]'
  end

  test "preparing coursework beyond the course preview still refreshes the study frame" do
    course = courses(:physics)
    course.create_learning_path!(material_ids: [materials(:physics_notes).id])
    4.times { |index| @user.courses.create!(name: "New course #{index}", created_at: course.created_at + (index + 1).minutes) }

    get home_path

    assert_select 'turbo-frame#study-calendar[data-controller="refresh-frame"][data-refresh-frame-url-value]'
    assert_select '[role="status"]', text: /Nova is preparing lessons for Physics/
  end

  test "day picker starts at local today and marks the selected date" do
    @user.update!(study_timezone: "America/Argentina/Buenos_Aires")
    travel_to Time.utc(2027, 1, 1, 1)
    sign_in_as @user
    get home_path
    assert_select ".day-picker a" do |days|
      assert_equal 7, days.size
      assert_equal home_path(date: "2026-12-31"), days.first["href"]
      assert_equal "Today", days.first.text
      assert_equal "date", days.first["aria-current"]
      assert_equal home_path(date: "2027-01-06"), days.last["href"]
    end
    ["2027-01-01", "2027-01-08"].each do |date|
      get home_path(date: date)
      assert_select ".day-picker a", count: 7
      assert_select ".day-picker a.selected[href=?][aria-current='date']", home_path(date: date), count: (date == "2027-01-01" ? 1 : 0)
      assert_select "#study-rest-title", "Room to breathe."
    end
    assert_select "a[aria-label='Previous day'], a[aria-label='Next day']", count: 0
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
      assert_select ".desk-lesson h2", "Yesterday's topic"
      assert_select ".topic-origin", text: /Originally scheduled for Oct 5, 2026/
    end

    session.update!(completed_at: Time.current)
    travel_to Time.utc(2026, 10, 8, 12)
    get home_path
    assert_equal Date.new(2026, 10, 7), session.reload.scheduled_on
    assert_select ".desk-lesson, .desk-plan-list button", text: /Yesterday's topic/, count: 0
  end

  # Picker and topics must remain inside the same frame for both populated and empty days.
  test "date navigation updates the calendar frame and its study time together" do
    travel_to Time.utc(2026, 10, 6, 12)
    @user.update!(study_timezone: "America/Argentina/Buenos_Aires")
    path = courses(:physics).create_learning_path!(status: :ready)
    path.study_sessions.create!(position: 0, topic: "Tomorrow's topic", minutes: 15, not_before: Date.new(2026, 10, 7))

    get home_path(date: "2026-10-07"), headers: { "Turbo-Frame" => "study-calendar" }

    assert_response :success
    assert_select "turbo-frame#study-calendar[target='_top'][data-turbo-action='advance']" do
      assert_select ".day-picker a[data-turbo-frame='study-calendar']", count: 7
      assert_select ".day-picker a[data-turbo-frame='study-calendar'][href=?]", home_path(date: "2026-10-06"), text: "Today"
      assert_select ".fortnight a[data-turbo-frame='study-calendar']", count: 14
      assert_select "#desk-plan-title", "Wednesday"
      assert_select ".desk-plan header small", "15 min left"
      assert_select ".desk-lesson h2", "Tomorrow's topic"
      assert_select ".desk-lesson form[data-turbo-frame]", count: 0
    end

    get home_path(date: "2026-10-08"), headers: { "Turbo-Frame" => "study-calendar" }
    assert_select "turbo-frame#study-calendar" do
      assert_select ".day-picker a[data-turbo-frame='study-calendar']", count: 7
      assert_select ".desk-lesson, .desk-plan-list", count: 0
      assert_select ".desk-rest", count: 1
      assert_select ".desk-rest p", "No lessons planned for this day."
      assert_select "img.desk-nova[src*='nova/celebrate']"
    end
  end

  test "an empty day offers the next lesson early or asks for coursework" do
    travel_to Time.utc(2026, 10, 6, 12)
    empty = @user.courses.create!(name: "Chemistry")

    get home_path
    assert_select ".desk-grid, .desk-plan", count: 0
    assert_select ".desk-rest #study-rest-title", "Your plan starts with your coursework."
    assert_select ".desk-rest a.btn.primary[href=?]", course_path(empty, tab: "materials"), text: "Add coursework"
    assert_select ".desk-rest-steps [aria-current='step']", text: /Add coursework/
    assert_select "img.desk-rest-nova[src*='nova/reading']"
    assert_select ".desk-todo", text: /Add your coursework/, count: 0

    path = courses(:physics).create_learning_path!(status: :ready)
    review = path.study_sessions.create!(position: 0, topic: "Old ideas", minutes: 10, purpose: "review", not_before: Date.new(2026, 10, 7))
    get home_path
    assert_select ".desk-rest #study-rest-title", text: /Tomorrow\s+Old ideas/
    assert_select ".desk-rest form[action=?]", start_study_session_path(review), count: 0
    assert_select ".desk-rest a[href=?]", calendar_path, text: "See the week"
    assert_select "img.desk-rest-nova[src*='nova/planner']"

    %w[learn practice].each do |purpose|
      review.update!(purpose: purpose)
      get home_path
      assert_select ".desk-rest form[action=?] button", start_study_session_path(review), text: "Start early"
      assert_select ".desk-todo form[action=?]", start_study_session_path(review), count: 0
    end
  end

  test "home shows only the four most recent courses" do
    5.times { |index| @user.courses.create!(name: "Course #{index}") }

    get home_path

    assert_response :success
    assert_includes response.body, "Course 4"
    assert_not_includes response.body, "Course 0"
  end

  test "user without courses can open home" do
    sign_in_as users(:new_student)

    get home_path

    assert_response :success
    assert_select "a[href='#{onboarding_path}']", text: /Set up my first course/
    assert_select ".course-welcome h2", "Your next chapter starts here."
    assert_select ".welcome-details", count: 0
    assert_select ".desk-grid, .desk-tiles, .week-card", count: 0
    assert_not_includes response.body, "Continue reading"
  end

  test "recommended action skips a completed topic and explains rescheduled work" do
    travel_to Time.utc(2026, 10, 6, 12)
    @user.update!(study_minutes: 60, study_days: [0, 1, 2, 3, 4, 5, 6])
    path = courses(:physics).create_learning_path!(status: :ready)
    completed = path.study_sessions.create!(topic: "Already studied", position: 0, minutes: 15, completed_at: Time.current)
    upcoming = path.study_sessions.create!(topic: "Pick up here", position: 1, minutes: 15)
    upcoming.assign_date!(Date.new(2026, 10, 5))

    get home_path

    assert_select ".desk-lesson:not([hidden]) h2", "Pick up here"
    assert_select ".desk-lesson:not([hidden]) form[action=?]", start_study_session_path(upcoming)
    assert_select ".desk-lesson:not([hidden]) form[action=?]", start_study_session_path(completed), count: 0
    assert_select ".desk-lesson:not([hidden]) .topic-origin", text: /unfinished topic has moved here/
    assert_nil upcoming.reload.completed_at
  end

  test "Today features the next lesson once and lists the rest of the day beside it" do
    travel_to Time.utc(2026, 10, 6, 12)
    @user.update!(study_minutes: 60, study_days: [0, 1, 2, 3, 4, 5, 6])
    path = courses(:physics).create_learning_path!(status: :ready)
    path.study_sessions.create!(topic: "First topic", position: 0, minutes: 15)
    path.study_sessions.create!(topic: "Second topic", position: 1, minutes: 15)

    get home_path

    assert_select ".desk-plan header small", "30 min left"
    assert_select ".desk-lesson:not([hidden]) h2", "First topic"
    assert_select ".desk-lesson[hidden] h2", "Second topic"
    assert_select ".desk-plan-list button[aria-pressed='true']", text: /First topic/
    assert_select ".desk-plan-list button[aria-pressed='false']", text: /Second topic/
  end

  test "week markers show only days with lessons and lime days that are complete" do
    travel_to Time.utc(2026, 10, 6, 12)
    path = courses(:physics).create_learning_path!(status: :ready)
    path.study_sessions.create!(topic: "Done topic", position: 0, minutes: 15, completed_at: Time.current).update_column(:scheduled_on, Date.new(2026, 10, 5))
    path.study_sessions.create!(topic: "Open topic", position: 1, minutes: 15).update_column(:scheduled_on, Date.new(2026, 10, 7))

    get home_path

    assert_select ".fortnight a[href=?] .fortnight-mark.is-done", home_path(date: "2026-10-05")
    assert_select ".fortnight a[href=?][aria-label$='lessons done']", home_path(date: "2026-10-05")
    assert_select ".fortnight a[href=?] .fortnight-mark.is-planned", home_path(date: "2026-10-07")
    assert_select ".fortnight a[href=?] .fortnight-mark:not(.is-done):not(.is-planned)", home_path(date: "2026-10-08")
    assert_select ".fortnight a.is-today[href=?]", home_path(date: "2026-10-06")
    assert_select ".fortnight a", count: 14
  end

  test "hiding This week keeps it out of the sidebar and Today until next Monday" do
    travel_to Time.utc(2026, 10, 7, 12)
    path = courses(:physics).create_learning_path!(status: :ready)
    path.study_sessions.create!(topic: "Forces", position: 0, minutes: 15)

    patch week_card_path
    assert_redirected_to home_path
    assert_equal Date.new(2026, 10, 7), @user.reload.week_card_hidden_on

    get home_path
    assert_select ".week-card", count: 0

    travel_to Time.utc(2026, 10, 12, 12)
    get home_path
    assert_select ".sidebar .week-card", count: 1
  end

  test "hiding This week over Turbo Stream removes the card without refreshing the page" do
    travel_to Time.utc(2026, 10, 7, 12)

    patch week_card_path, as: :turbo_stream

    assert_response :success
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    assert_select 'turbo-stream[action="remove"][targets=".week-card"]'
    assert_equal Date.new(2026, 10, 7), @user.reload.week_card_hidden_on
  end

  test "Today's widget row shows the day's progress beside the weather, radio and lock" do
    travel_to Time.utc(2026, 10, 6, 12)
    path = courses(:physics).create_learning_path!(status: :ready)
    path.study_sessions.create!(topic: "Vectors", position: 0, minutes: 15, completed_at: Time.current).update_column(:scheduled_on, Date.new(2026, 10, 6))
    path.study_sessions.create!(topic: "Forces", position: 1, minutes: 30).update_column(:scheduled_on, Date.new(2026, 10, 6))

    get home_path

    assert_select ".today-widgets[data-controller=today-widgets]" do
      assert_select ".widget-weather [data-today-widgets-target=weatherNow]"
      assert_select ".widget-radio button[data-action='today-widgets#toggleRadio']"
      assert_select ".widget-lock .widget-knob[role=switch][aria-checked=false]"
      assert_select ".widget-progress b", "15 of 45 min"
      assert_select ".widget-progress small", "30 min to go"
    end
  end

  test "on a day with nothing planned the progress widget counts the week" do
    travel_to Time.utc(2026, 10, 6, 12)
    path = courses(:physics).create_learning_path!(status: :ready)
    path.study_sessions.create!(topic: "Vectors", position: 0, minutes: 20, completed_at: Time.utc(2026, 10, 5, 15)).update_column(:scheduled_on, Date.new(2026, 10, 5))

    get home_path

    assert_select ".widget-progress b", "20 min this week"
    assert_select ".widget-progress small", "Nothing planned today"
  end

  test "Today lists another student's work in no card" do
    path = courses(:compilers).create_learning_path!(status: :ready)
    path.study_sessions.create!(topic: "Parsing secrets", position: 0, minutes: 15, completed_at: Time.current)
    path.study_sessions.create!(topic: "Lexing secrets", position: 1, minutes: 15)

    get home_path

    assert_not_includes response.body, "secrets"
    assert_select ".desk-lesson, .desk-plan-list button", text: /Compilers/, count: 0
  end

  test "a fully completed day lists its lessons without a next step" do
    travel_to Time.utc(2026, 10, 6, 12)
    path = courses(:physics).create_learning_path!(status: :ready)
    path.study_sessions.create!(topic: "Forces", position: 0, minutes: 15, completed_at: Time.current).update_column(:scheduled_on, Date.new(2026, 10, 6))

    get home_path

    assert_select ".desk-lesson.is-done h2", "Forces"
    assert_select ".desk-lesson .desk-done", text: /Done/
    assert_select ".desk-lesson form .btn.primary", count: 0
    assert_select "#page-title + p", "That’s everything. Go rest, you’ve earned it."
  end

  test "Today leads with the exam period day dots and an exam-aware lesson reason" do
    travel_to Time.utc(2026, 10, 9, 12)
    create_exam_course
    paused = @user.courses.create!(name: "History")
    start_exam_period(paused_course_ids: [ paused.id ])

    get home_path

    assert_response :success
    assert_select "#page-title", "Day 5 of your exam period."
    assert_select ".exam-days[role='img'] .is-today", count: 1
    assert_select ".exam-days i.is-exam[title*='Computer Science final']", count: 1
    assert_select ".desk-lesson:not([hidden]) p", /Learn for the Computer Science final, in 4 days\./
    assert_select ".desk-tile.next-class-reminder", count: 0
  end

  test "Today shows each final with its date, coverage and pace" do
    travel_to Time.utc(2026, 10, 9, 12)
    create_exam_course
    start_exam_period

    get home_path

    assert_select ".exam-tiles .exam-tile", count: 1 do
      assert_select "small", text: /Computer Science/
      assert_select "strong", "Oct 13"
      assert_select "b", "Tuesday · in 4 days"
      assert_select "small", "6 of 8 topics covered"
      assert_select ".exam-pace.is-ahead", "Ahead"
    end
  end

  test "same-date finals share the dot and fortnight labels" do
    travel_to Time.utc(2026, 10, 9, 12)
    create_exam_course
    other = @user.courses.create!(name: "History")
    other.exams.create!(title: "History final", date: Date.new(2026, 10, 13))
    start_exam_period

    get home_path

    assert_select ".exam-days i.is-exam[title*='Computer Science final'][title*='History final']", count: 1
    assert_select ".fortnight a[href=?][aria-label*='Computer Science final'][aria-label*='History final']", home_path(date: "2026-10-13")
  end

  test "Today treats only a course's latest exam as its final" do
    travel_to Time.utc(2026, 10, 9, 12)
    course = create_exam_course
    course.exams.create!(title: "Computer Science midterm", date: Date.new(2026, 10, 6))
    start_exam_period

    get home_path

    assert_select ".exam-tile", count: 1
    assert_select ".exam-tile", text: /Oct 13/
    assert_select ".exam-tile", text: /midterm/, count: 0
    assert_select ".exam-days i.is-exam", count: 1
    assert_select ".exam-days i[title*='midterm']", count: 0
    assert_select ".fortnight .fortnight-mark.is-exam", count: 1
    assert_select ".fortnight a[href=?] .fortnight-mark.is-exam", home_path(date: "2026-10-06"), count: 0
    assert_select ".desk-lesson:not([hidden]) p", /Computer Science final/
  end

  test "a final outside a shortened period still beats an in-period midterm" do
    travel_to Time.utc(2026, 10, 9, 12)
    course = create_exam_course
    course.exams.create!(title: "Computer Science midterm", date: Date.new(2026, 10, 8))
    start_exam_period(ends_on: Date.new(2026, 10, 10), break_ends_on: Date.new(2026, 10, 17))

    get home_path

    assert_select ".exam-tile", count: 1
    assert_select ".exam-tile strong", "Oct 13"
    assert_select ".exam-tile", text: /midterm/, count: 0
    assert_select ".exam-days i.is-exam", count: 0
    assert_select ".fortnight .fortnight-mark.is-exam", count: 1
    assert_select ".fortnight a[href=?] .fortnight-mark.is-exam", home_path(date: "2026-10-13"), count: 1
    assert_select ".desk-lesson:not([hidden]) p", /Computer Science final/
  end

  test "Today shows exam study progress, the two-week calendar and paused courses" do
    travel_to Time.utc(2026, 10, 9, 12)
    create_exam_course
    paused = @user.courses.create!(name: "History", emoji: "🏛️")
    paused.exams.create!(title: "History final", date: Date.new(2026, 10, 12))
    start_exam_period(paused_course_ids: [ paused.id ])

    get home_path

    assert_select ".exam-tile", count: 1
    assert_select ".exam-tile", text: /Computer Science/
    assert_select ".exam-tile", text: /History/, count: 0
    assert_select ".exam-days i.is-exam", count: 1
    assert_select ".exam-days i[title*='History']", count: 0
    assert_select ".fortnight .fortnight-mark.is-exam", count: 1
    assert_select ".fortnight a[href=?] .fortnight-mark.is-exam", home_path(date: "2026-10-12"), count: 0
    assert_select ".exam-study .desk-tile", count: 3
    assert_select ".exam-study .desk-tile", text: /Study today/ do
      assert_select "strong", "1h"
      assert_select "small", "2 lessons · of 2h a day"
    end
    assert_select ".exam-study .desk-tile", text: /Studied so far/ do
      assert_select "strong", "3h"
      assert_select "small", "since Oct 5"
    end
    assert_select ".exam-study .fortnight .is-exam", minimum: 1
    assert_select ".desk-paused", text: /Paused until after the break:.*History/
  end

  test "an exam day leads with the good-luck hero and a light plan" do
    travel_to Time.utc(2026, 10, 13, 12)
    create_exam_course
    start_exam_period(ends_on: Date.new(2026, 10, 15), break_ends_on: Date.new(2026, 10, 22))

    get home_path

    assert_select ".desk-head.exam-hero #page-title", "Good luck on your Computer Science final."
    assert_select ".exam-hero .exam-days .is-today", count: 1
    assert_select ".exam-hero p", /You’ve covered 6 of 8 topics. Nothing new today\./
    assert_select ".exam-hero .exam-days i.is-exam", count: 1
    assert_select ".desk-grid, .desk-lesson", count: 0
    assert_select ".exam-day", count: 1
    assert_select ".exam-check-in", count: 0
  end

  test "several finals on one day are listed together in the hero" do
    travel_to Time.utc(2026, 10, 13, 12)
    create_exam_course
    other = @user.courses.create!(name: "History", emoji: "🏛️")
    other.exams.create!(title: "History final", date: Date.new(2026, 10, 13))
    start_exam_period(ends_on: Date.new(2026, 10, 15), break_ends_on: Date.new(2026, 10, 22))

    get home_path

    assert_select ".exam-hero #page-title", "Good luck on your finals today."
    assert_select ".exam-hero-list li", count: 2
    assert_select ".exam-hero-list", text: /Computer Science final/
    assert_select ".exam-hero-list", text: /History final/
  end

  test "an exam outside the active period does not lead with the hero" do
    travel_to Time.utc(2026, 10, 13, 12)
    create_exam_course
    start_exam_period(ends_on: Date.new(2026, 10, 12), break_ends_on: Date.new(2026, 10, 13))

    get home_path

    assert_select ".exam-hero, .break-hero", count: 0
    assert_select "#page-title", /Good afternoon, Ada/
  end

  test "the day after an exam opens with the Nova check-in once and it can be dismissed" do
    travel_to Time.utc(2026, 10, 14, 12)
    create_exam_course
    start_exam_period(ends_on: Date.new(2026, 10, 15), break_ends_on: Date.new(2026, 10, 22))

    get home_path

    assert_select ".exam-check-in", count: 1
    assert_select ".exam-check-in .nova-bubble--nova p", "How did Computer Science go?"
    assert_select ".exam-check-in .nova-suggestions button", count: 3
    assert_select ".exam-check-in .nova-suggestions button", text: /Went well/
    assert_select ".exam-check-in .nova-suggestions button", text: /Okay/
    assert_select ".exam-check-in .nova-suggestions button", text: /Rough/

    exam = @user.courses.find_by!(name: "Computer Science").exams.first
    exam.update!(check_in_dismissed_at: Time.current)
    get home_path
    assert_select ".exam-check-in", count: 0
  end

  test "an answered check-in leaves the exam out of the plan" do
    travel_to Time.utc(2026, 10, 14, 12)
    course = create_exam_course
    start_exam_period(ends_on: Date.new(2026, 10, 15), break_ends_on: Date.new(2026, 10, 22))
    course.exams.first.update!(outcome: "okay")

    get home_path

    assert_select ".exam-check-in", count: 0
    assert_select ".exam-tile", count: 0
  end

  test "the break leads with the wrap-up and no plan" do
    travel_to Time.utc(2026, 10, 17, 12)
    create_exam_course
    history = @user.courses.create!(name: "History", emoji: "🏛️")
    rough = history.exams.create!(title: "History final", date: Date.new(2026, 10, 12), outcome: "rough")
    retake = history.exams.create!(title: "History retake", date: Date.new(2026, 10, 25), retake_of: rough)
    period = start_exam_period
    @user.courses.find_by!(name: "Computer Science").exams.first.update!(outcome: "good")
    period.update!(final_exam_ids: [ retake.id ])

    get home_path

    assert_response :success
    assert_select "#page-title", "You made it through."
    assert_select ".desk-head.break-hero .exam-days .is-break", minimum: 1
    assert_select ".desk-head.break-hero p", /On break through Oct 20, no plan\. Here’s how your exam period went\./
    assert_select ".break-stats .break-stat", count: 3
    assert_select ".break-stat", text: /Exams taken/ do
      assert_select "strong", "2"
    end
    assert_select ".break-stat", text: /Hours studied/ do
      assert_select "strong", "3h"
    end
    assert_select ".break-stat", text: /Topics covered/ do
      assert_select "strong", "6"
    end
    assert_select ".break-result", count: 2
    assert_select ".break-result", text: /Computer Science.*Oct 13.*Went well/m
    assert_select ".break-result", text: /History.*Oct 12.*Retake Oct 25.*Rough/m
    assert_select ".break-new-semester", count: 0
    assert_select ".sidebar .week-card", count: 0
    assert_select ".desk-lesson, .desk-plan, .desk-rest, .today-widgets, .desk-week, .desk-todo, .next-class-reminder", count: 0
  end

  test "a future break day cannot show the wrap-up before the break starts" do
    travel_to Time.utc(2026, 10, 9, 12)
    create_exam_course
    start_exam_period

    get home_path(date: "2026-10-15")

    assert_select ".break-hero, .break-stats", count: 0
    assert_select "#page-title", /Good afternoon, Ada/
  end

  test "the sidebar stays quiet across a break selection" do
    travel_to Time.utc(2026, 10, 17, 12)
    create_exam_course
    start_exam_period

    get home_path(date: "2026-10-22")

    assert_select ".break-hero", count: 0
    assert_select ".sidebar .week-card", count: 0
  end

  test "a selected day inside the break keeps the wrap-up" do
    travel_to Time.utc(2026, 10, 17, 12)
    create_exam_course
    start_exam_period

    get home_path(date: "2026-10-19")

    assert_select ".desk-head.break-hero #page-title", "You made it through."
    assert_select ".break-stats", count: 1
    assert_select ".sidebar .week-card", count: 0
    assert_select ".desk-tile.next-class-reminder", count: 0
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

  test "the new semester prompt appears only in the last two break days" do
    travel_to Time.utc(2026, 10, 20, 12)
    create_exam_course
    start_exam_period

    get home_path

    assert_select ".break-new-semester" do
      assert_select "h2", "New semester?"
      assert_select "p", "Update class times, archive finished courses, add new ones. Last time you studied 2h a day."
      assert_select "a.btn.primary[href=?]", courses_path, text: "Set up courses"
    end
  end

  test "the semester returns after the break ends" do
    travel_to Time.utc(2026, 10, 21, 12)
    create_exam_course
    start_exam_period

    get home_path

    assert_select ".break-hero, .break-stats, .break-new-semester", count: 0
    assert_select "#page-title", /Good afternoon, Ada/
    assert_select ".desk-tile.next-class-reminder"
  end

  test "Today keeps the semester desk before the exam period starts" do
    travel_to Time.utc(2026, 10, 4, 12)
    course = @user.courses.create!(name: "Physics")
    path = course.learning_path
    path.update!(status: :ready)
    path.study_sessions.create!(position: 0, topic: "Forces", minutes: 15)
    start_exam_period

    get home_path

    assert_select "#page-title", /Good afternoon, Ada/
    assert_select ".exam-days, .exam-tile", count: 0
    assert_select ".desk-tile.next-class-reminder"
  end

  test "another date in the period keeps the semester desk" do
    travel_to Time.utc(2026, 10, 9, 12)
    create_exam_course
    start_exam_period

    get home_path(date: "2026-10-10")

    assert_select "#page-title", /Good afternoon, Ada/
    assert_select ".exam-days, .exam-tile", count: 0
    assert_select ".desk-tile.next-class-reminder"
  end

  test "quick recall keeps an unrevealed answer inside its lesson" do
    travel_to Time.utc(2026, 10, 7, 12)
    exercise = { "question" => "Why do objects accelerate?", "answer" => "A net force acts." }
    lesson = create_ready_lesson(topic: "Forces", exercises: [exercise])
    lesson.study_session.update!(completed_at: Time.current)

    get home_path
    assert_select ".sidebar .week-card article[data-day='2026-10-06'] b", "Why do objects accelerate?"
    assert_select ".sidebar .week-card article[data-day='2026-10-06'] a[href=?]", lesson_path(lesson, exercise_index: 0, anchor: "exercise-0"), text: "Answer it"
    assert_not_includes response.body, "A net force acts."

    Lesson::Practice.new(lesson).reveal!(0)
    get home_path
    assert_select ".sidebar .week-card article[data-day='2026-10-06'] details p", "A net force acts."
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
