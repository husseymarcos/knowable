require "test_helper"

class Calendar::MonthTest < ActiveSupport::TestCase
  setup do
    travel_to Time.utc(2026, 10, 6, 12)
    @user = users(:ada)
    @course = courses(:physics)
    @course.exams.create!(title: "Physics midterm", date: Date.new(2026, 10, 15))
    path = @course.create_learning_path!(status: :ready)
    topic = path.study_sessions.create!(position: 0, topic: "Forces", minutes: 20)
    # Pin the date directly (bypassing the schedule input): a lesson on the exam
    # day itself is outside what the planner would choose, and this test arranges
    # planner output rather than exercising the planner.
    topic.update_column(:scheduled_on, Date.new(2026, 10, 15))
  end

  test "header counts include exams hidden by the topics filter" do
    calendar = Calendar::Month.new(@user, { month: "2026-10", event_type: "topics" })

    assert_equal 1, calendar.summary_lessons
    assert_equal 20, calendar.summary_minutes
    assert_equal 1, calendar.summary_exams
    assert_empty calendar.exams_by_date
    assert_equal [ "Forces" ], calendar.topics_by_date[Date.new(2026, 10, 15)].map(&:topic)
  end

  test "topic sessions preload only the path and course columns the grid reads" do
    physics_path = @course.learning_path
    physics_path.update_columns(source_notes: "wide notes", presentation_html: "<p>wide</p>")
    @user.update_columns(schedule_refreshed_on: Date.new(2026, 10, 6))

    sql = []
    counter = ->(event) { sql << event.payload[:sql].to_s if event.payload[:name] != "SCHEMA" }
    calendar = nil
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") do
      calendar = Calendar::Month.new(@user, { month: "2026-10" })
    end

    path_sql = sql.select { |query| query.include?(%(FROM "learning_paths")) }
    assert path_sql.any?, "expected a learning_paths query, ran: #{sql.inspect}"
    path_sql.each do |query|
      assert_no_match(/"learning_paths"\."(source_notes|presentation_html|milestones)"/, query)
      assert_includes query, %("learning_paths"."course_id")
    end
    session = calendar.topics_by_date[Date.new(2026, 10, 15)].first
    assert_equal @course.name, session.course.name
    assert_equal @course.emoji, session.course.emoji
    assert_raises(ActiveModel::MissingAttributeError) { session.learning_path.milestones }
  end

  test "header counts include topics hidden by the exams filter" do
    calendar = nil
    assert_queries_match(/FROM "study_sessions" INNER JOIN/, count: 1) do
      calendar = Calendar::Month.new(@user, { month: "2026-10", event_type: "exams" })
    end

    assert_equal 1, calendar.summary_lessons
    assert_equal 20, calendar.summary_minutes
    assert_equal 1, calendar.summary_exams
    assert_empty calendar.topics_by_date
    assert_equal [ "Physics midterm" ], calendar.exams_by_date[Date.new(2026, 10, 15)].map(&:title)
  end

  test "header counts survive the classes filter with no event rows loaded" do
    calendar = Calendar::Month.new(@user, { month: "2026-10", event_type: "classes" })

    assert_equal 1, calendar.summary_lessons
    assert_equal 20, calendar.summary_minutes
    assert_equal 1, calendar.summary_exams
    assert_empty calendar.exams_by_date
    assert_empty calendar.topics_by_date
  end

  test "header counts and rows respect the course filter" do
    biology = @user.courses.create!(name: "Biology")
    biology.exams.create!(title: "Biology exam", date: Date.new(2026, 10, 15))
    path = biology.learning_path || biology.create_learning_path!(status: :ready)
    topic = path.study_sessions.create!(position: 0, topic: "Cells", minutes: 45)
    topic.update_column(:scheduled_on, Date.new(2026, 10, 15))

    calendar = Calendar::Month.new(@user, { month: "2026-10", course_id: biology.id.to_s })

    assert_equal biology, calendar.filter_course
    assert_equal 1, calendar.summary_lessons
    assert_equal 45, calendar.summary_minutes
    assert_equal 1, calendar.summary_exams
    assert_equal [ "Biology exam" ], calendar.exams_by_date[Date.new(2026, 10, 15)].map(&:title)
    assert_equal [ "Cells" ], calendar.topics_by_date[Date.new(2026, 10, 15)].map(&:topic)
  end

  test "garbage course ids match no course, as find_by did" do
    [ "abc", "" ].each do |garbage|
      calendar = Calendar::Month.new(@user, { month: "2026-10", course_id: garbage })

      assert_nil calendar.filter_course
      assert_equal 1, calendar.summary_lessons
      assert_equal 1, calendar.summary_exams
    end

    calendar = Calendar::Month.new(@user, { month: "2026-10", course_id: @course.id })
    assert_nil calendar.filter_course
  end

  test "course ids cast the way find_by cast them" do
    calendar = Calendar::Month.new(@user, { month: "2026-10", course_id: "#{@course.id}abc" })

    assert_equal @course, calendar.filter_course
  end

  test "an empty month reports zero minutes rather than nil" do
    calendar = Calendar::Month.new(@user, { month: "2026-11" })

    assert_equal 0, calendar.summary_lessons
    assert_equal 0, calendar.summary_minutes
    assert_equal 0, calendar.summary_exams
  end

  test "final_check_rows reuses the preloaded exams for the stored finals" do
    created = 3.times.map do |index|
      course = @user.courses.create!(name: "Row course #{index}")
      [ course, course.exams.create!(title: "Row final #{index}", date: Date.new(2026, 10, 10 + index)) ]
    end
    @user.exam_periods.create!(
      starts_on: Date.new(2026, 10, 5),
      ends_on: Date.new(2026, 10, 20),
      break_ends_on: Date.new(2026, 10, 27),
      daily_minutes: 120,
      paused_course_ids: [],
      final_exam_ids: created.map { |_, exam| exam.id }
    )

    calendar = nil
    assert_queries_match(/FROM "exams" INNER JOIN "courses"/, count: 0) do
      calendar = Calendar::Month.new(@user, { month: "2026-10" })
      calendar.final_check_rows
    end

    rows_by_course = calendar.final_check_rows.index_by { |row| row[:course].id }
    created.each { |course, exam| assert_equal exam.date, rows_by_course[course.id][:date] }
  end

  test "exam rows keep date and title order" do
    @course.exams.create!(title: "Aardvark quiz", date: Date.new(2026, 10, 15))

    calendar = Calendar::Month.new(@user, { month: "2026-10" })

    assert_equal [ "Aardvark quiz", "Physics midterm" ], calendar.exams_by_date[Date.new(2026, 10, 15)].map(&:title)
  end
end
