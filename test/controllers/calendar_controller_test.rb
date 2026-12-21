require "test_helper"

class CalendarControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:ada)
    sign_in_as @user
  end

  test "shows saved exams across the student's courses without exposing other users" do
    course = @user.courses.create!(name: "Biology")
    courses(:physics).exams.create!(title: "Mechanics midterm", date: Date.new(2026, 10, 15))
    course.exams.create!(title: "Biology exam", date: Date.new(2026, 10, 15))
    courses(:compilers).exams.create!(title: "Private compiler exam", date: Date.new(2026, 10, 15))

    get calendar_path(month: "2026-10")

    assert_response :success
    assert_select "#calendar-month", "October 2026"
    assert_select ".calendar-chip.is-exam", count: 2
    assert_includes response.body, "Mechanics midterm"
    assert_includes response.body, "Biology exam"
    assert_not_includes response.body, "Private compiler exam"
    assert_select ".sidebar a[aria-current='page'][href=?]", calendar_path
    assert_select ".app-sidebar-nav a[href=?], .app-mobile-nav a[href=?]", summaries_path, summaries_path, count: 0
  end

  test "month navigation crosses years and leap February includes every day" do
    get calendar_path(month: "2026-12")
    assert_select "a[aria-label='Next month'][href=?]", calendar_path(month: "2027-01")
    get calendar_path(month: "2024-02")
    assert_select "td time[datetime='2024-02-29']", count: 1
    assert_select ".calendar-grid tbody tr", count: 5
  end

  test "shows scheduled topics alongside exams with lesson actions and no other user's topics" do
    travel_to Time.utc(2026, 10, 6, 12)
    own_path = courses(:physics).create_learning_path!(status: :ready)
    other_path = courses(:compilers).create_learning_path!(status: :ready)
    first = own_path.study_sessions.create!(position: 0, topic: "Forces", minutes: 15, not_before: Date.new(2026, 10, 15))
    second = own_path.study_sessions.create!(position: 1, topic: "Motion", minutes: 15, scheduled_on: Date.new(2026, 10, 15), completed_at: Time.current)
    other_path.study_sessions.create!(position: 0, topic: "Private topic", minutes: 15, scheduled_on: Date.new(2026, 10, 15))
    @user.courses.create!(name: "Biology").exams.create!(title: "Biology exam", date: Date.new(2026, 10, 15))

    get calendar_path(month: "2026-10", date: "2026-10-15")

    assert_response :success
    assert_select ".calendar-chip.is-exam", count: 1
    assert_select ".calendar-chip.is-topic", count: 1
    assert_select ".calendar-more", text: /\+1\s*more/
    assert_select ".calendar-agenda-item.is-topic", count: 2
    assert_select ".calendar-agenda-item.is-topic form[action=?] button", start_study_session_path(first), text: "Start"
    assert_select ".calendar-agenda-item.is-topic form[action=?] button", start_study_session_path(second), text: "Revisit"
    assert_select ".calendar-agenda-item.is-exam", count: 1
    assert_not_includes response.body, "Private topic"
  end

  # Compact chips keep accessible event names and open the selected day’s agenda.
  # The current-day cue is a colour plus a dark fill, so it also needs a non-colour signal.
  test "adjacent month topics open their month and daily rollovers retain the original date" do
    travel_to Time.utc(2026, 10, 6, 12)
    @user.update!(study_days: [0, 1, 2, 3, 4, 5, 6], study_minutes: 15)
    path = courses(:physics).create_learning_path!(status: :ready)
    topic = path.study_sessions.create!(position: 0, topic: "Carried-over topic", minutes: 15)
    topic.assign_date!(Date.new(2026, 10, 5))
    adjacent = path.study_sessions.create!(position: 1, topic: "Next month topic", minutes: 15, scheduled_on: Date.new(2026, 11, 1), not_before: Date.new(2026, 11, 1))

    get calendar_path(month: "2026-10")

    assert_equal Date.new(2026, 10, 6), topic.reload.scheduled_on
    assert_select "#calendar-agenda small", "Originally scheduled for Oct 5, 2026"
    assert_select "a.calendar-chip.is-topic[href=?]", calendar_path(month: "2026-11", date: "2026-11-01", anchor: "calendar-agenda")

    get calendar_path(month: "2026-11", date: "2026-11-01")
    assert_select ".calendar-agenda-item.is-topic form[action=?] button", start_study_session_path(adjacent), text: "Start"
  end

  test "adjacent-month exam chips open that month's details" do
    courses(:physics).exams.create!(title: "September exam", date: Date.new(2026, 9, 30))
    get calendar_path(month: "2026-10")
    assert_select "a.calendar-chip.is-exam[href=?]", calendar_path(month: "2026-09", date: "2026-09-30", anchor: "calendar-agenda")
  end

  test "defaults to the student's local month and tolerates invalid input" do
    @user.update!(study_timezone: "America/Argentina/Buenos_Aires")
    travel_to Time.utc(2026, 11, 1, 1) do
      [nil, "invalid", "2026-13", { unexpected: "month" }].each do |month|
        get calendar_path, params: { month: month }
        assert_response :success
        assert_select "#calendar-month", "October 2026"
        assert_select "time[aria-current='date'][datetime='2026-10-31']"
      end
    end
  end

  test "an empty calendar invites a first course and requires sign in" do
    sign_in_as users(:new_student)
    get calendar_path(month: "2026-10")
    assert_response :success
    assert_select ".desk-head p", "Nothing scheduled in October yet. Add an exam or a class."
    assert_select "a[href=?]", new_course_path, text: "Add a course"
    assert_select ".calendar-agenda-empty strong", "A clear day."
    delete session_path
    get calendar_path
    assert_redirected_to login_path(return_to: calendar_path)
  end

  test "course filter scopes the grid and daily agenda to owned courses" do
    biology = @user.courses.create!(name: "Biology")
    biology.exams.create!(title: "Biology assessment", date: Date.new(2026, 10, 15))
    courses(:physics).exams.create!(title: "Physics assessment", date: Date.new(2026, 10, 15))
    get calendar_path(month: "2026-10", date: "2026-10-15", course_id: biology.id)
    assert_response :success
    assert_select "#calendar-agenda b", text: "Biology assessment"
    assert_not_includes response.body, "Physics assessment"
    get calendar_path(month: "2026-10", date: "2026-10-15", course_id: courses(:compilers).id)
    assert_response :success
    assert_select "#calendar-agenda b", text: "Physics assessment"
  end

  test "class meetings show on their weekdays and can be filtered" do
    travel_to Time.utc(2026, 10, 6, 12)
    course = courses(:physics)
    course.update!(class_days: [ 4 ], class_time: "10:00")

    get calendar_path(month: "2026-10", date: "2026-10-15")

    assert_select ".desk-head p", "Weekly classes in October. No lessons or exams yet."
    assert_select "a.calendar-chip.is-class[aria-label=?]", "Physics class at 10:00", minimum: 1
    assert_select "a.calendar-chip.is-class", count: 5
    assert_select ".calendar-agenda-item.is-class b", "Physics class"
    assert_select ".calendar-agenda-item.is-class small", "10:00 · Every Thursday"

    get calendar_path(month: "2026-10", event_type: "classes")
    assert_select ".calendar-chip.is-topic, .calendar-chip.is-exam", count: 0
    assert_select ".calendar-chip.is-class", count: 5

    get calendar_path(month: "2026-10", event_type: "exams")
    assert_select ".calendar-chip.is-class", count: 0
  end

  test "event filters apply to the grid and daily agenda while preserving course and month" do
    travel_to Time.utc(2026, 10, 6, 12)
    course = courses(:physics)
    course.exams.create!(title: "October assessment", date: Date.new(2026, 10, 15))
    path = course.create_learning_path!(status: :ready)
    topic = path.study_sessions.create!(position: 0, topic: "A study topic", minutes: 20, not_before: Date.new(2026, 10, 15))
    topic.assign_date!(Date.new(2026, 10, 15))

    get calendar_path(month: "2026-10", date: "2026-10-15", course_id: course.id, event_type: "exams")
    assert_select ".calendar-chip.is-topic, .calendar-agenda-item.is-topic", count: 0
    assert_select ".desk-head p", "1 lesson, 1 exam and about 20 minutes of study in October."
    assert_select "#calendar-agenda b", text: "October assessment"
    assert_select ".calendar-type-filter a[aria-current='page']", text: "Exams"
    assert_select "a[aria-label='Next month'][href=?]", calendar_path(month: "2026-11", course_id: course.id, event_type: "exams")
    assert_select "form.calendar-filter-form[data-action='change->calendar-filter#submit']" do
      assert_select "input[name='month'][value='2026-10']"
      assert_select "input[name='date'][value='2026-10-15']"
      assert_select "input[name='event_type'][value='exams']"
    end

    get calendar_path(month: "2026-10", date: "2026-10-15", event_type: "topics")
    assert_select ".calendar-chip.is-exam, .calendar-agenda-item.is-exam", count: 0
    assert_select ".calendar-agenda-item.is-topic b", text: "A study topic"
    assert_select "section.calendar-month-card[aria-label='Month calendar']"

    get calendar_path(month: "2026-10", event_type: "invalid")
    assert_select ".calendar-type-filter a[aria-current='page']", text: "All events"
    assert_select ".calendar-chip.is-topic", count: 1
    assert_select ".calendar-chip.is-exam", count: 1
  end

  test "selected day validates shape and stays in the requested month" do
    ["invalid", "2026-11-01", "2026-02-31", { unexpected: "date" }].each do |value|
      get calendar_path(month: "2026-10", date: value)
      assert_response :success
      assert_select "td.is-selected time[datetime^='2026-10']", count: 1
    end
  end

  test "adds an exam from the calendar and returns to its date" do
    travel_to Time.utc(2026, 10, 6, 12)
    course = courses(:physics)

    assert_difference -> { course.exams.count }, 1 do
      post course_exams_path(course), params: { exam: { title: "Midterm", date: "2026-10-20" }, return_to: "calendar" }
    end

    assert_redirected_to calendar_path(month: "2026-10", date: "2026-10-20")
    assert_equal "Exam added. Nova moved your lessons to fit its date.", flash[:notice]

    follow_redirect!
    assert_select ".calendar-agenda-item.is-exam b", "Midterm"
  end

  test "a rejected exam returns to the calendar with an alert" do
    course = courses(:physics)

    assert_no_difference -> { course.exams.count } do
      post course_exams_path(course), params: { exam: { title: "", date: "2026-10-20" }, return_to: "calendar" }
    end

    assert_redirected_to calendar_path(month: "2026-10", date: "2026-10-20")
    assert_equal "Title can't be blank", flash[:alert]
  end

  test "adds a class day from the calendar without dropping the course's other days" do
    travel_to Time.utc(2026, 10, 6, 12)
    course = courses(:physics)
    course.update!(class_days: [ 1 ], class_time: "09:00")

    get calendar_path(month: "2026-10")

    post calendar_class_days_path, params: { course_id: course.id, date: "2026-10-20", class_time: "10:00" }

    assert_redirected_to calendar_path(month: "2026-10", date: "2026-10-20")
    assert_equal [ 1, 2 ], course.reload.class_days.sort
    assert_equal "10:00", course.class_time
    assert_equal "Class added. Tuesday at 10:00 now repeats on your calendar.", flash[:notice]

    follow_redirect!
    assert_select "a.calendar-chip.is-class", minimum: 1
    assert_select ".calendar-agenda-item.is-class b", "Physics class"
  end

  test "a class needs a time and a real date" do
    course = courses(:physics)

    post calendar_class_days_path, params: { course_id: course.id, date: "2026-10-20", class_time: "" }
    assert_redirected_to calendar_path(month: "2026-10", date: "2026-10-20")
    assert_equal "Choose a class start time.", flash[:alert]
    assert_empty course.reload.class_days

    post calendar_class_days_path, params: { course_id: course.id, date: "not-a-date", class_time: "10:00" }
    assert_redirected_to calendar_path
    assert_equal "Choose a class date and time.", flash[:alert]
  end
end
