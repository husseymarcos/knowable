require "test_helper"

class Course::OverviewTest < ActiveSupport::TestCase
  setup do
    @user = users(:ada)
    @course = courses(:physics)
  end

  test "syncs a missing learning path and reports plan_preparing? when materials exist without sessions" do
    assert_nil @course.learning_path

    overview = Course::Overview.new(@course, user: @user)

    assert_not_nil overview.learning_path
    assert_predicate overview, :plan_preparing?

    overview.learning_path.update!(status: :error, error_message: "Generation failed")
    assert_not overview.plan_preparing?
  end

  test "plan_preparing? is false when the course has no materials or already has sessions" do
    empty_course = @user.courses.create!(name: "Empty")
    assert_not Course::Overview.new(empty_course, user: @user).plan_preparing?

    # Deleting the last file while an in-flight plan still references it returns to the coursework prompt.
    empty_course.learning_path.update!(status: :generating, material_ids: [ 999 ])
    empty_overview = Course::Overview.new(empty_course, user: @user)
    assert_predicate empty_overview, :awaiting_coursework?
    assert_not empty_overview.plan_preparing?

    path = @course.create_learning_path!(status: :ready)
    session = path.study_sessions.create!(topic: "Forces", position: 0, minutes: 15)
    overview = Course::Overview.new(@course, user: @user)
    assert_not overview.plan_preparing?
    assert_equal session, overview.next_session
  end

  test "study_path reuses the already-loaded sessions with no second study_sessions query" do
    travel_to Time.utc(2026, 10, 6, 12) do
      path = @course.create_learning_path!(status: :ready)
      session = path.study_sessions.create!(topic: "Forces", position: 0, minutes: 15)
      session.update_column(:scheduled_on, Date.new(2026, 10, 6))
      @user.update_columns(schedule_refreshed_on: Date.new(2026, 10, 6))
      overview = Course::Overview.new(@course, user: @user)
      assert overview.sessions.any?

      assert_queries_match(/FROM "study_sessions"/, count: 0) do
        overview.study_path.current
        overview.study_path.days
        overview.study_path.unplaced
      end

      assert_equal [ session.id ], overview.study_path.current.map(&:id)
    end
  end

  test "study_path reuses the loaded exams with no second exams query and leaves overview.exams unmutated" do
    travel_to Time.utc(2026, 10, 6, 12) do
      @course.create_learning_path!(status: :ready)
      @user.update_columns(schedule_refreshed_on: Date.new(2026, 10, 6))
      past = @course.exams.create!(title: "Past", date: Date.new(2026, 10, 5))
      today_exam = @course.exams.create!(title: "Today", date: Date.new(2026, 10, 6))
      future = @course.exams.create!(title: "Final", date: Date.new(2026, 10, 20))
      overview = Course::Overview.new(@course, user: @user)
      assert_equal [ past.id, today_exam.id, future.id ], overview.exams.map(&:id)

      assert_queries_match(/FROM "exams"/, count: 0) do
        overview.study_path.days
        overview.study_path.exams_today
      end

      assert_equal [ today_exam.id ], overview.study_path.exams_today.map(&:id)
      assert_equal [ [ future.id ] ], overview.study_path.days.map { |day| day.exams.map(&:id) }
      assert_equal [ past.id, today_exam.id, future.id ], overview.exams.map(&:id)
      assert_same @course, overview.exams.find { |exam| exam.id == future.id }.course
    end
  end

  test "next_exam respects the student's study timezone" do
    @user.update!(study_timezone: "America/Argentina/Buenos_Aires")
    travel_to Time.utc(2027, 1, 1, 1) do # Dec 31, 2026 in Buenos Aires
      past_exam = @course.exams.create!(title: "Past", date: Date.new(2026, 12, 30))
      today_exam = @course.exams.create!(title: "Today", date: Date.new(2026, 12, 31))
      @course.exams.create!(title: "Later", date: Date.new(2027, 1, 10))

      overview = Course::Overview.new(@course, user: @user)
      assert_equal today_exam, overview.next_exam
      assert_not_equal past_exam, overview.next_exam
    end
  end

  test "shows the active period final and its pace" do
    travel_to Time.utc(2026, 10, 10, 12) do
      @user.update!(study_timezone: "UTC")
      exam = @course.exams.create!(title: "Physics final", date: Date.new(2026, 10, 15))
      create_period

      overview = Course::Overview.new(@course, user: @user)

      assert_predicate overview, :exam_period_active?
      assert_equal exam, overview.exam_period_exam
      assert_equal :behind, overview.exam_period_pace(exam)
    end
  end

  test "exam_period_pace reuses already-loaded sessions with no study_sessions query" do
    travel_to Time.utc(2026, 10, 10, 12) do
      @user.update!(study_timezone: "UTC")
      path = @course.create_learning_path!(status: :ready)
      path.study_sessions.create!(topic: "Forces", position: 0, minutes: 15)
      exam = @course.exams.create!(title: "Physics final", date: Date.new(2026, 10, 15))
      create_period

      overview = Course::Overview.new(@course, user: @user)
      overview.progress # the course page loads sessions via progress before pace

      assert_queries_match(/FROM "study_sessions"/, count: 0) do
        assert_equal :behind, overview.exam_period_pace(exam)
      end
    end
  end

  test "exam_period_pace does not inject this course's sessions into another course's exam" do
    travel_to Time.utc(2026, 10, 10, 12) do
      @user.update!(study_timezone: "UTC")
      path = @course.create_learning_path!(status: :ready)
      path.study_sessions.create!(topic: "Forces", position: 0, minutes: 15)
      other_course = @user.courses.create!(name: "Other")
      other_exam = other_course.exams.create!(title: "Other final", date: Date.new(2026, 10, 15))
      create_period

      overview = Course::Overview.new(@course, user: @user)
      overview.progress

      assert_queries_match(/FROM "study_sessions"/, count: 1) do
        assert_equal :behind, overview.exam_period_pace(other_exam)
      end
    end
  end

  test "the period countdown is absent outside the exam period" do
    travel_to Time.utc(2026, 10, 20, 12) do
      @user.update!(study_timezone: "UTC")
      @course.exams.create!(title: "Physics final", date: Date.new(2026, 10, 22))
      create_period

      overview = Course::Overview.new(@course, user: @user)

      assert_not_predicate overview, :exam_period_active?
      assert_nil overview.exam_period_exam
      assert_nil overview.exam_period_pace(overview.next_exam)
    end
  end

  test "lessons_from lists cited sessions once, in plan order" do
    path = @course.create_learning_path!(status: :ready, milestones: [
      { "title" => "Cells", "minutes" => 15, "sources" => [ "notes", "notes" ] },
      { "title" => "Genes", "minutes" => 15, "sources" => [ "Notes", "worksheet" ] },
      { "title" => "Evolution", "minutes" => 15, "sources" => [ "other" ] }
    ])
    now = Time.current
    StudySession.insert_all!([
      { learning_path_id: path.id, topic: "Genes", position: 1, minutes: 15, created_at: now, updated_at: now },
      { learning_path_id: path.id, topic: "Cells", position: 0, minutes: 15, created_at: now, updated_at: now },
      { learning_path_id: path.id, topic: "Evolution", position: 2, minutes: 15, created_at: now, updated_at: now }
    ])
    cells, genes, evolution = path.study_sessions.order(:position).to_a
    notes = create_material(@course, filename: "notes.txt", status: :ready)
    worksheet = create_material(@course, filename: "worksheet.txt", status: :ready)
    other = create_material(@course, filename: "other.txt", status: :ready)
    missing = create_material(@course, filename: "missing.txt", status: :ready)

    overview = Course::Overview.new(@course, user: @user)

    assert_equal [ cells, genes ], overview.lessons_from(notes)
    assert_equal [ genes ], overview.lessons_from(worksheet)
    assert_equal [ evolution ], overview.lessons_from(other)
    assert_empty overview.lessons_from(missing)
  end

  test "lessons_from counts match full-session semantics, including review and practice duplicates" do
    path = @course.create_learning_path!(status: :ready, milestones: [
      { "title" => "Cells", "minutes" => 15, "sources" => [ "notes", "notes" ] },
      { "title" => "Genes", "minutes" => 15, "sources" => [ "Notes", "worksheet" ] },
      { "title" => "Evolution", "minutes" => 15, "sources" => [ "other" ] }
    ])
    # Created out of plan order; scheduled_on is set last because creating a
    # session reschedules the unfinished ones.
    practice = path.study_sessions.create!(topic: "Cells practice", position: 0, minutes: 15, purpose: "practice")
    genes = path.study_sessions.create!(topic: "Genes", position: 1, minutes: 15, purpose: "learn")
    review = path.study_sessions.create!(topic: "Cells review", position: 0, minutes: 15, purpose: "review")
    cells = path.study_sessions.create!(topic: "Cells", position: 0, minutes: 15, purpose: "learn")
    evolution = path.study_sessions.create!(topic: "Evolution", position: 2, minutes: 15, purpose: "learn")
    genes.update_column(:scheduled_on, Date.new(2026, 9, 1))
    cells.update_column(:scheduled_on, Date.new(2026, 9, 2))
    review.update_column(:scheduled_on, Date.new(2026, 9, 3))
    evolution.update_column(:scheduled_on, Date.new(2026, 9, 4))

    notes = create_material(@course, filename: "notes.txt", status: :ready)
    worksheet = create_material(@course, filename: "worksheet.txt", status: :ready)
    other = create_material(@course, filename: "other.txt", status: :ready)

    overview = Course::Overview.new(@course, user: @user)

    # Plan order is [scheduled_on || 9999, position, id]: the unscheduled
    # practice session sorts last, and review/practice sessions sharing
    # position 0 count alongside the learn session at that position.
    assert_equal [ genes.id, cells.id, review.id, practice.id ], overview.lessons_from(notes).map(&:id)
    assert_equal [ genes.id ], overview.lessons_from(worksheet).map(&:id)
    assert_equal [ evolution.id ], overview.lessons_from(other).map(&:id)
    assert_equal 4, overview.lessons_from(notes).size
    assert overview.lessons_from(notes).any?

    # Cross-check counts against the full-session index (the unchanged
    # sessions memo plus StudySession#sources) computed independently here.
    oracle = Course::Overview.new(@course, user: @user)
    { "notes" => notes, "worksheet" => worksheet, "other" => other }.each do |name, material|
      expected_ids = oracle.sessions.select { |session| session.sources.map { |source| source.to_s.downcase }.uniq.include?(name) }.map(&:id)
      assert_equal expected_ids, overview.lessons_from(material).map(&:id)
    end
  end

  test "lessons_from reuses already-loaded sessions without another pluck" do
    path = @course.create_learning_path!(status: :ready, milestones: [
      { "title" => "Cells", "minutes" => 15, "sources" => [ "notes" ] }
    ])
    session = path.study_sessions.create!(topic: "Cells", position: 0, minutes: 15, purpose: "learn")
    session.update_column(:scheduled_on, Date.new(2026, 9, 1))
    notes = create_material(@course, filename: "notes.txt", status: :ready)

    overview = Course::Overview.new(@course, user: @user)
    assert overview.sessions.any?

    assert_queries_match(/FROM "study_sessions"/, count: 0) do
      assert_equal [ session.id ], overview.lessons_from(notes).map(&:id)
    end
  end

  test "lessons_from plucks only id, position and scheduled_on, with no lesson_cards load" do
    path = @course.create_learning_path!(status: :ready, milestones: [
      { "title" => "Cells", "minutes" => 15, "sources" => [ "notes" ] }
    ])
    path.study_sessions.create!(topic: "Cells", position: 0, minutes: 15)
    notes = create_material(@course, filename: "notes.txt", status: :ready)

    overview = Course::Overview.new(@course, user: @user)

    sql = []
    counter = lambda do |event|
      sql << event.payload[:sql].to_s if event.payload[:name] != "SCHEMA"
    end
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") do
      overview.lessons_from(notes)
    end

    session_sql = sql.select { |query| query.include?(%(FROM "study_sessions")) }
    assert_equal 1, session_sql.size
    assert_includes session_sql.first, %("study_sessions"."id")
    assert_includes session_sql.first, %("study_sessions"."position")
    assert_includes session_sql.first, %("study_sessions"."scheduled_on")
    assert_no_match(/SELECT \*|"\w+"\.\*/, session_sql.first)
    assert sql.none? { |query| query.include?("lesson_cards") }, "expected no lesson_cards query, ran: #{sql.inspect}"
  end

  test "a paused course's final is not the active period exam even when it still has a date" do
    travel_to Time.utc(2026, 10, 10, 12) do
      @user.update!(study_timezone: "UTC")
      exam = @course.exams.create!(title: "Physics final", date: Date.new(2026, 10, 15))
      create_period(paused_course_ids: [ @course.id ], final_exam_ids: [ exam.id ])

      overview = Course::Overview.new(@course, user: @user)

      assert_predicate overview, :exam_period_paused?
      assert_nil overview.exam_period_exam
    end
  end

  test "an answered final is not the active period exam" do
    travel_to Time.utc(2026, 10, 10, 12) do
      @user.update!(study_timezone: "UTC")
      exam = @course.exams.create!(title: "Physics final", date: Date.new(2026, 10, 15), outcome: "good")
      create_period(final_exam_ids: [ exam.id ])

      overview = Course::Overview.new(@course, user: @user)

      assert_nil overview.exam_period_exam
    end
  end

  private
    def create_period(attributes = {})
      @user.exam_periods.create!({
        starts_on: Date.new(2026, 10, 5), ends_on: Date.new(2026, 10, 16),
        break_ends_on: Date.new(2026, 10, 23), daily_minutes: 120, paused_course_ids: []
      }.merge(attributes))
    end
end
