require "test_helper"

class StudyScheduleTest < ActiveSupport::TestCase
  setup do
    travel_to Time.utc(2026, 10, 5, 12)
    @user = users(:ada)
    @user.update!(study_minutes: 15, study_days: [1, 2, 3, 4, 5])
  end

  test "reviews bypass prerequisites but practice at the same position still blocks later lessons" do
    path = courses(:physics).create_learning_path!(status: :ready)
    rows = [
      { position: 0, topic: "Learn", purpose: "learn", not_before: nil },
      { position: 0, topic: "Practice", purpose: "practice", not_before: Date.new(2026, 10, 8) },
      { position: 1, topic: "Next lesson", purpose: "learn", not_before: nil },
      { position: 1, topic: "Review", purpose: "review", not_before: Date.new(2026, 10, 6) }
    ]
    path.study_sessions.insert_all!(rows.map { |row| row.merge(minutes: 15) })

    StudySchedule.new(@user).rebuild!

    assert_equal [Date.new(2026, 10, 5), Date.new(2026, 10, 8), Date.new(2026, 10, 9), Date.new(2026, 10, 6)], path.study_sessions.order(:id).pluck(:scheduled_on)
  end

  test "rebuild preloads only the planner columns from paths, courses and exams" do
    course = courses(:physics)
    course.update!(class_days: [ 1 ], class_time: "10:00")
    path = course.create_learning_path!(status: :ready, priority_position: 0, source_notes: "wide notes", presentation_html: "<p>wide</p>")
    path.study_sessions.create!(position: 0, topic: "Forces", minutes: 15)
    course.exams.create!(title: "Midterm", date: Date.new(2026, 10, 20), topics: "wide topics")

    sql = []
    counter = ->(event) { sql << event.payload[:sql].to_s if event.payload[:name] != "SCHEMA" }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") do
      StudySchedule.new(@user).rebuild!
    end

    path_sql = sql.select { |query| query.include?(%(FROM "learning_paths")) }
    assert path_sql.any?, "expected a learning_paths query, ran: #{sql.inspect}"
    path_sql.each do |query|
      assert_no_match(/"learning_paths"\."(source_notes|presentation_html|milestones)"/, query)
      assert_includes query, %("learning_paths"."priority_position")
    end
    course_sql = sql.select { |query| query.match?(/FROM "courses" WHERE "courses"\."id" (?:IN|=)/) && query.include?(%("courses"."class_days")) }
    assert course_sql.any?, "expected a narrow courses preload, ran: #{sql.inspect}"
    course_sql.each { |query| assert_no_match(/"courses"\."(teaching_notes|description)"/, query) }
    exam_sql = sql.select { |query| query.include?(%(FROM "exams")) }
    assert exam_sql.any?, "expected an exams preload, ran: #{sql.inspect}"
    exam_sql.each do |query|
      assert_includes query, %("exams"."positions")
      assert_no_match(/"exams"\."(topics|title|outcome)"/, query)
    end
  end

  test "rebuild loads completions from local midnight onward to reserve study time" do
    @user.update!(study_timezone: "Asia/Tokyo")
    path = courses(:physics).create_learning_path!(status: :ready)
    midnight = Time.utc(2026, 10, 4, 15)
    path.study_sessions.insert_all!([ midnight - 1.second, midnight, midnight + 1.day, nil ].each_with_index.map do |time, position|
      { position: position, topic: "Lesson #{position}", minutes: 15, completed_at: time }
    end)

    loaded = 0
    count_sessions = lambda do |event|
      loaded += event.payload[:record_count] if event.payload[:class_name] == "StudySession"
    end
    ActiveSupport::Notifications.subscribed(count_sessions, "instantiation.active_record") do
      StudySchedule.new(@user).rebuild!
    end

    assert_equal 3, loaded
    assert_equal Date.new(2026, 10, 7), path.study_sessions.unfinished.sole.scheduled_on
  end

  test "a reused scheduler recalculates rankings after course inputs change" do
    path = courses(:physics).create_learning_path!(status: :ready)
    first = path.study_sessions.create!(position: 0, topic: "Physics", minutes: 15)
    other_course = @user.courses.create!(name: "Biology")
    second = other_course.learning_path.study_sessions.create!(position: 0, topic: "Biology", minutes: 15)
    schedule = StudySchedule.new(@user)
    schedule.rebuild!
    assert_equal Date.new(2026, 10, 5), first.reload.scheduled_on

    other_course.update!(class_days: [2])
    schedule.rebuild!

    assert_equal Date.new(2026, 10, 5), second.reload.scheduled_on
    assert_equal Date.new(2026, 10, 6), first.reload.scheduled_on
  end

  test "refresh leaves blocked schedules alone until the next study day" do
    path = courses(:physics).create_learning_path!(status: :ready)
    session = path.study_sessions.create!(position: 0, topic: "Long lesson", minutes: 30)
    assert_nil session.reload.scheduled_on
    schedule = StudySchedule.new(@user.reload)
    schedule.stub(:rebuild!, -> { flunk "Repeated same-day rebuild" }) { schedule.refresh! }

    travel 1.day do
      next_day = StudySchedule.new(@user.reload)
      assert_changes -> { @user.reload.schedule_refreshed_on }, to: next_day.clock.today do
        next_day.refresh!
      end
    end
    assert_nil session.reload.scheduled_on
    @user.update!(study_minutes: 30)
    assert_equal schedule.clock.today, session.reload.scheduled_on
  end

  test "refresh enqueues lesson preparation when a lesson is missing in the prefetch window" do
    path = courses(:physics).create_learning_path!(status: :ready)
    session = path.study_sessions.create!(position: 0, topic: "Forces", minutes: 15)
    StudySchedule.new(@user).rebuild!
    assert_equal Date.new(2026, 10, 5), session.reload.scheduled_on

    travel 1.day do
      assert_enqueued_jobs 1, only: PrepareLessonsJob do
        StudySchedule.new(@user.reload).refresh!
      end
    end
  end

  test "refresh skips lesson preparation when every lesson in the prefetch window is prepared" do
    path = courses(:physics).create_learning_path!(status: :ready)
    session = path.study_sessions.create!(position: 0, topic: "Forces", minutes: 15)
    StudySchedule.new(@user).rebuild!
    session.prepare_lesson!

    travel 1.day do
      assert_no_enqueued_jobs only: PrepareLessonsJob do
        StudySchedule.new(@user.reload).refresh!
      end
    end
  end

  test "an exam prioritizes prerequisites ahead of an unrelated course" do
    unrelated = @user.courses.create!(name: "Unrelated course")
    path_b = unrelated.learning_path
    path_b.update!(status: :ready, milestones: [])
    path_b.study_sessions.create!(position: 0, topic: "Unrelated topic", minutes: 15)
    path = courses(:physics).create_learning_path!(material_ids: [materials(:physics_notes).id])
    perform_enqueued_jobs
    courses(:physics).reload
    path.reload
    courses(:physics).exams.create!(title: "Exam", date: Date.new(2026, 10, 7), positions: [1])
    schedule = StudySchedule.new(@user)
    schedule.rebuild!
    assert_equal [Date.new(2026, 10, 5), Date.new(2026, 10, 6)], path.study_sessions.order(:position).pluck(:scheduled_on)
    assert_empty schedule.conflicts
  end

  test "tomorrow's class gets preparation first while availability and completed work are preserved" do
    @user.update!(study_days: [1, 2, 3, 4, 5])
    later = @user.courses.create!(name: "Friday class", class_days: [5])
    sooner = @user.courses.create!(name: "Tuesday class", class_days: [2])
    [later, sooner].each do |course|
      course.learning_path.update!(status: :ready)
      course.learning_path.study_sessions.create!(position: 0, topic: "Prepare for class", minutes: 15)
    end
    StudySchedule.new(@user).rebuild!
    assert_equal Date.new(2026, 10, 5), sooner.study_sessions.first.scheduled_on
    assert_equal Date.new(2026, 10, 6), later.study_sessions.first.scheduled_on
    session = sooner.study_sessions.first
    session.update!(completed_at: Time.current)
    later.update!(class_days: [])
    assert session.reload.completed?
    assert_equal Date.new(2026, 10, 5), session.scheduled_on
  end

  test "deleting a course frees capacity without moving completed or postponed sessions" do
    occupied = courses(:physics).create_learning_path!(status: :ready)
    occupied.study_sessions.create!(position: 0, topic: "Forces", minutes: 15)
    course = @user.courses.create!(name: "Biology")
    path = course.learning_path
    session = path.study_sessions.create!(position: 0, topic: "Cells", minutes: 15)
    postponed = path.study_sessions.create!(position: 1, topic: "Genes", minutes: 15, not_before: Date.new(2026, 10, 7))
    completed = path.study_sessions.create!(position: 2, topic: "Introduction", minutes: 15, scheduled_on: Date.new(2026, 10, 2), completed_at: 3.days.ago)
    assert_equal Date.new(2026, 10, 6), session.reload.scheduled_on

    courses(:physics).destroy!

    assert_equal Date.new(2026, 10, 5), session.reload.scheduled_on
    assert_equal Date.new(2026, 10, 7), postponed.reload.scheduled_on
    assert_equal Date.new(2026, 10, 2), completed.reload.scheduled_on
    assert completed.completed?
  end

  test "session changes and availability changes immediately update the schedule" do
    path = courses(:physics).create_learning_path!(status: :ready)
    first = path.study_sessions.create!(position: 0, topic: "Forces", minutes: 15)
    second = path.study_sessions.create!(position: 1, topic: "Motion", minutes: 15)
    assert_equal Date.new(2026, 10, 5), first.reload.scheduled_on
    assert_equal Date.new(2026, 10, 6), second.reload.scheduled_on

    @user.update!(study_minutes: 30)
    assert_equal Date.new(2026, 10, 5), second.reload.scheduled_on
    first.update!(minutes: 30)
    assert_equal Date.new(2026, 10, 6), second.reload.scheduled_on
    first.update!(completed_at: Time.current)
    @user.update!(study_days: [3])
    assert_equal Date.new(2026, 10, 5), first.reload.scheduled_on
    assert_equal Date.new(2026, 10, 7), second.reload.scheduled_on
    second.update!(not_before: Date.new(2026, 10, 14))
    assert_equal Date.new(2026, 10, 14), second.reload.scheduled_on
  end

  test "exam and priority changes reorder sessions without caller rebuilds" do
    first_path = courses(:physics).create_learning_path!(status: :ready, milestones: [{ "title" => "Forces" }])
    first = first_path.study_sessions.create!(position: 0, topic: "Forces", minutes: 15)
    course = @user.courses.create!(name: "Biology")
    path = course.learning_path
    path.update!(milestones: [{ "title" => "Cells" }])
    second = path.study_sessions.create!(position: 0, topic: "Cells", minutes: 15)
    assert_equal Date.new(2026, 10, 6), second.reload.scheduled_on

    exam = course.exams.create!(title: "Exam", date: Date.new(2026, 10, 6), positions: [0])
    assert_equal Date.new(2026, 10, 5), second.reload.scheduled_on
    assert_equal Date.new(2026, 10, 6), first.reload.scheduled_on
    exam.destroy!
    assert_equal Date.new(2026, 10, 5), first.reload.scheduled_on
    path.update!(priority_position: 0)
    assert_equal Date.new(2026, 10, 5), second.reload.scheduled_on
    second.destroy!
    assert_equal Date.new(2026, 10, 5), first.reload.scheduled_on
  end

  test "review minimum dates win over exam deadlines and conflicting dates can recover" do
    path = courses(:physics).create_learning_path!(status: :ready, milestones: [{ "title" => "Forces" }])
    review = path.study_sessions.create!(position: 0, topic: "Review forces", minutes: 15, purpose: "review", not_before: Date.new(2026, 10, 8))
    exam = courses(:physics).exams.create!(title: "Exam", date: Date.new(2026, 10, 7), positions: [0])
    assert_nil review.reload.scheduled_on
    assert_includes StudySchedule.new(@user).conflicts, review

    exam.update!(date: Date.new(2026, 10, 9))
    assert_equal Date.new(2026, 10, 8), review.reload.scheduled_on
  end

  test "deleting a learning path frees capacity and deleting its user removes remaining courses and sessions" do
    path = courses(:physics).create_learning_path!(status: :ready)
    path.study_sessions.create!(position: 0, topic: "Forces", minutes: 15)
    course = @user.courses.create!(name: "Biology")
    session = course.learning_path.study_sessions.create!(position: 0, topic: "Cells", minutes: 15)
    path.update!(priority_position: 0)
    assert_equal Date.new(2026, 10, 6), session.reload.scheduled_on

    path.destroy!
    assert_equal Date.new(2026, 10, 5), session.reload.scheduled_on
    course.exams.create!(title: "Exam", date: Date.new(2026, 10, 9))
    @user.destroy!
    assert_not StudySession.exists?(session.id)
    assert_not Course.exists?(course.id)
  end

  test "generated paths publish final dates without intermediate displacement history" do
    assert_final_batch_dates do |course|
      path = course.create_learning_path!(material_ids: [materials(:physics_notes).id])
      path.generate!
      path
    end
  end

  test "coursework additions publish final dates and prepare the new lessons once" do
    assert_final_batch_dates do |course|
      path = course.create_learning_path!(status: :ready)
      update = path.coursework_updates.create!(status: :ready, milestones: [
        { "title" => "Forces", "minutes" => 15 },
        { "title" => "Motion", "minutes" => 15 }
      ])
      assert_enqueued_jobs 1, only: PrepareLessonsJob do
        update.apply!
      end
      assert update.reload.applied_at.present?
      assert_no_difference "StudySession.count" do
        update.apply!
      end
      path
    end
  end

  test "an invalid batch rolls back its sessions without scheduling or lesson preparation" do
    path = courses(:physics).create_learning_path!(status: :ready)
    session = path.study_sessions.create!(position: 0, topic: "Existing", minutes: 15)
    history = session.reload.schedule_history
    assert_no_difference "StudySession.count" do
      assert_no_enqueued_jobs only: PrepareLessonsJob do
        assert_raises(ActiveRecord::RecordInvalid) do
          StudySession.publish!(path, start: 1, milestones: [
            { "title" => "Valid", "minutes" => 15 },
            { "title" => "", "minutes" => 15 }
          ])
        end
      end
    end
    assert_equal Date.new(2026, 10, 5), session.reload.scheduled_on
    assert_equal history, session.schedule_history
    session.update!(minutes: 30)
    assert_nil session.reload.scheduled_on
  end

  test "publishing many sessions enqueues lesson preparation once" do
    path = courses(:physics).create_learning_path!(status: :ready)
    milestones = 30.times.map { |index| { "title" => "Topic #{index}", "minutes" => 15 } }

    assert_enqueued_jobs 1, only: PrepareLessonsJob do
      StudySession.publish!(path, milestones: milestones)
    end
    assert_equal 30, path.study_sessions.count
  end

  test "a rolled back publish enqueues no lesson preparation" do
    path = courses(:physics).create_learning_path!(status: :ready)

    assert_no_enqueued_jobs only: PrepareLessonsJob do
      assert_raises(RuntimeError) do
        ApplicationRecord.transaction(requires_new: true) do
          StudySession.publish!(path, milestones: [ { "title" => "Forces", "minutes" => 15 } ])
          raise "stop"
        end
      end
    end
    assert_empty path.study_sessions
  end

  test "scheduling a review or a practice session enqueues lesson preparation once each" do
    path = courses(:physics).create_learning_path!(status: :ready)
    session = path.study_sessions.create!(position: 0, topic: "Forces", minutes: 30)
    schedule = StudySchedule.new(@user)

    assert_enqueued_jobs 1, only: PrepareLessonsJob do
      schedule.record_outcome!(session, outcome: "correct")
    end
    assert_enqueued_jobs 1, only: PrepareLessonsJob do
      schedule.record_outcome!(session, outcome: "needs_practice")
    end
  end

  test "a correct answer earns spaced reviews and stops after the last interval" do
    path = courses(:physics).create_learning_path!(status: :ready)
    session = path.study_sessions.create!(position: 0, topic: "Forces", minutes: 30)
    schedule = StudySchedule.new(@user)

    3.times do |index|
      schedule.record_outcome!(session, outcome: "correct")
      review = path.study_sessions.where(purpose: "review").order(:id).last
      assert_equal Date.new(2026, 10, 8 + [ 0, 4, 11 ][index]), review.not_before
      assert_equal "Forces", review.topic
      assert_equal 10, review.minutes
    end

    assert_no_difference -> { path.study_sessions.count } do
      schedule.record_outcome!(session, outcome: "correct")
    end
  end

  test "a gap earns one short practice session on the same topic" do
    path = courses(:physics).create_learning_path!(status: :ready)
    session = path.study_sessions.create!(position: 0, topic: "Forces", minutes: 60)
    schedule = StudySchedule.new(@user)

    schedule.record_outcome!(session, outcome: "needs_practice")

    practice = path.study_sessions.find_by!(purpose: "practice", position: 0)
    assert_equal "Forces", practice.topic
    assert_equal 15, practice.minutes
    assert_nil practice.completed_at

    assert_no_difference -> { path.study_sessions.count } do
      schedule.record_outcome!(session, outcome: "needs_practice")
    end
  end

  test "an exam deadline pulls a review earlier than its interval" do
    course = courses(:physics)
    path = course.create_learning_path!(status: :ready, milestones: [ { "title" => "Forces" } ])
    session = path.study_sessions.create!(position: 0, topic: "Forces", minutes: 15)
    course.exams.create!(title: "Exam", date: Date.new(2026, 10, 7), positions: [ 0 ])

    StudySchedule.new(@user).record_outcome!(session, outcome: "correct")

    review = path.study_sessions.find_by!(purpose: "review")
    assert_equal Date.new(2026, 10, 6), review.not_before
    assert_equal Date.new(2026, 10, 6), review.scheduled_on
  end

  test "a rebuild batches large date moves and leaves settled sessions alone" do
    path = courses(:physics).create_learning_path!(status: :ready)
    path.study_sessions.insert_all!(60.times.map do |index|
      {
        position: index / 2, topic: "Topic #{index}", purpose: index.odd? ? "review" : "learn",
        minutes: 10, scheduled_on: Date.new(2026, 9, 1),
        created_at: Time.current, updated_at: Time.current
      }
    end)
    @user.update_columns(study_minutes: 240)
    schedule = StudySchedule.new(@user)

    schedule.rebuild!
    sessions = path.study_sessions.order(:id).to_a
    assert sessions.all? { |session| session.scheduled_on.present? }
    assert sessions.all? { |session| session.schedule_history.one? }
    settled = sessions.map { |session| [ session.scheduled_on, session.schedule_history, session.updated_at ] }

    travel 1.hour do
      schedule.rebuild!
      assert_equal settled, path.study_sessions.order(:id).pluck(:scheduled_on, :schedule_history, :updated_at)

      @user.update_columns(study_days: [ 0 ])
      schedule.rebuild!
      moved = path.study_sessions.order(:id).to_a
      assert moved.all? { |session| session.scheduled_on.wday == 0 }
      assert moved.all? { |session| session.schedule_history.size == 2 }
      assert moved.all? { |session| session.updated_at == Time.current }
    end
  end

  test "a backlog across several courses keeps every move within availability" do
    paths = 5.times.map do |course_index|
      course = @user.courses.create!(name: "Backlog #{course_index}")
      path = course.learning_path
      path.update!(status: :ready)
      path.study_sessions.insert_all!(45.times.map do |position|
        {
          learning_path_id: path.id, position: position, topic: "Backlog #{course_index}-#{position}",
          purpose: "learn", minutes: 15, scheduled_on: Date.new(2026, 9, 1), completed_at: nil,
          not_before: nil, created_at: Time.current, updated_at: Time.current
        }
      end)
      path
    end
    @user.update_columns(study_minutes: 120)

    schedule = StudySchedule.new(@user)
    schedule.rebuild!

    sessions = StudySession.where(learning_path_id: paths.map(&:id)).to_a
    assert_equal 225, sessions.size
    assert sessions.all? { |session| session.scheduled_on.present? }
    assert sessions.all? { |session| session.scheduled_on >= schedule.clock.today }
    assert sessions.all? { |session| session.scheduled_on.wday.in?(@user.study_days) }
    assert sessions.all? { |session| session.schedule_history.one? }
    assert sessions.all? { |session| session.schedule_history.last.except("at") == { "from" => "2026-09-01", "to" => session.scheduled_on.iso8601 } }
    assert sessions.group_by(&:scheduled_on).all? { |_date, day| day.sum(&:minutes) <= @user.study_minutes }
    paths.each do |path|
      dates = path.study_sessions.order(:position).pluck(:scheduled_on)
      assert_equal dates.sort, dates
    end
  end

  test "an exam period plans the nearest final first" do
    near = @user.courses.create!(name: "Near final")
    far = @user.courses.create!(name: "Far final")
    near.learning_path.update!(status: :ready)
    far.learning_path.update!(status: :ready)
    near_session = near.learning_path.study_sessions.create!(position: 0, topic: "Near topic", minutes: 60)
    far_session = far.learning_path.study_sessions.create!(position: 0, topic: "Far topic", minutes: 60)
    near.exams.create!(title: "Near final", date: Date.new(2026, 10, 8))
    far.exams.create!(title: "Far final", date: Date.new(2026, 10, 12))
    build_exam_period(ends_on: Date.new(2026, 10, 13), daily_minutes: 60)

    assert_equal Date.new(2026, 10, 5), near_session.reload.scheduled_on
    assert_equal Date.new(2026, 10, 6), far_session.reload.scheduled_on
  end

  test "the day before an exam only holds short reviews" do
    course = @user.courses.create!(name: "Final course")
    path = course.learning_path
    path.update!(status: :ready)
    learn = path.study_sessions.create!(position: 0, topic: "Big lesson", minutes: 60, not_before: Date.new(2026, 10, 7))
    review = path.study_sessions.create!(position: 0, topic: "Light review", minutes: 10, purpose: "review", not_before: Date.new(2026, 10, 7))
    course.exams.create!(title: "Final", date: Date.new(2026, 10, 8))
    build_exam_period(ends_on: Date.new(2026, 10, 9), daily_minutes: 120)

    assert_equal Date.new(2026, 10, 7), review.reload.scheduled_on
    assert_nil learn.reload.scheduled_on
  end

  test "an exam day holds no study for the course sitting it, but other courses can use it" do
    exam_course = @user.courses.create!(name: "Exam course")
    exam_course.learning_path.update!(status: :ready)
    exam_session = exam_course.learning_path.study_sessions.create!(position: 0, topic: "Exam morning", minutes: 60, not_before: Date.new(2026, 10, 7))
    exam_course.exams.create!(title: "Final", date: Date.new(2026, 10, 7))
    other_course = @user.courses.create!(name: "Other course")
    other_course.learning_path.update!(status: :ready)
    other_session = other_course.learning_path.study_sessions.create!(position: 0, topic: "Other work", minutes: 60, not_before: Date.new(2026, 10, 7))
    build_exam_period(ends_on: Date.new(2026, 10, 8), daily_minutes: 60)

    assert_nil exam_session.reload.scheduled_on
    assert_equal Date.new(2026, 10, 7), other_session.reload.scheduled_on
  end

  test "an exam period uses its daily budget every day, including weekends" do
    travel_to Time.utc(2026, 10, 3, 12)
    course = @user.courses.create!(name: "Weekend final")
    path = course.learning_path
    path.update!(status: :ready)
    first = path.study_sessions.create!(position: 0, topic: "Saturday topic", minutes: 60)
    second = path.study_sessions.create!(position: 1, topic: "Sunday topic", minutes: 60)
    course.exams.create!(title: "Final", date: Date.new(2026, 10, 6))
    build_exam_period(starts_on: Date.new(2026, 10, 3), ends_on: Date.new(2026, 10, 7), daily_minutes: 60)

    assert_equal [ Date.new(2026, 10, 3), Date.new(2026, 10, 4) ], [ first.reload.scheduled_on, second.reload.scheduled_on ]
    assert_equal [ 6, 0 ], [ first.scheduled_on.wday, second.scheduled_on.wday ]
  end

  test "courses without a final get no plan during the exam period" do
    final_course = @user.courses.create!(name: "With final")
    paused_course = @user.courses.create!(name: "No final")
    final_course.learning_path.update!(status: :ready)
    paused_course.learning_path.update!(status: :ready)
    final_session = final_course.learning_path.study_sessions.create!(position: 0, topic: "Final topic", minutes: 60)
    paused_session = paused_course.learning_path.study_sessions.create!(position: 0, topic: "Paused topic", minutes: 60)
    final_course.exams.create!(title: "Final", date: Date.new(2026, 10, 9))
    build_exam_period(ends_on: Date.new(2026, 10, 10), daily_minutes: 60, paused_course_ids: [ paused_course.id ])

    assert_equal Date.new(2026, 10, 5), final_session.reload.scheduled_on
    assert_nil paused_session.reload.scheduled_on
  end

  test "an exam period ignores class preparation when ordering courses" do
    later_class = @user.courses.create!(name: "Friday class", class_days: [ 5 ], class_time: "09:00")
    sooner_class = @user.courses.create!(name: "Tuesday class", class_days: [ 2 ], class_time: "09:00")
    [ later_class, sooner_class ].each do |course|
      course.learning_path.update!(status: :ready)
      course.learning_path.study_sessions.create!(position: 0, topic: "#{course.name} topic", minutes: 60)
      course.exams.create!(title: "Final", date: Date.new(2026, 10, 9))
    end
    build_exam_period(ends_on: Date.new(2026, 10, 10), daily_minutes: 60)

    assert_equal Date.new(2026, 10, 5), later_class.learning_path.study_sessions.first.reload.scheduled_on
    assert_equal Date.new(2026, 10, 6), sooner_class.learning_path.study_sessions.first.reload.scheduled_on
  end

  test "the break clears the plan and schedules nothing during it" do
    course = @user.courses.create!(name: "Final course")
    path = course.learning_path
    path.update!(status: :ready)
    session = path.study_sessions.create!(position: 0, topic: "Final topic", minutes: 60)
    course.exams.create!(title: "Final", date: Date.new(2026, 10, 8))
    build_exam_period(ends_on: Date.new(2026, 10, 9), break_ends_on: Date.new(2026, 10, 16), daily_minutes: 60)
    assert_equal Date.new(2026, 10, 5), session.reload.scheduled_on

    travel_to Time.utc(2026, 10, 10, 12) do
      StudySchedule.new(@user).rebuild!

      assert_nil session.reload.scheduled_on
      assert_empty @user.study_sessions.where(scheduled_on: Date.new(2026, 10, 9)...Date.new(2026, 10, 16))
    end
  end

  test "semester settings and paused courses return after the break" do
    travel_to Time.utc(2026, 10, 16, 12)
    course = @user.courses.create!(name: "Final course")
    paused_course = @user.courses.create!(name: "Paused course")
    course.learning_path.update!(status: :ready)
    paused_course.learning_path.update!(status: :ready)
    first = course.learning_path.study_sessions.create!(position: 0, topic: "First", minutes: 15)
    second = course.learning_path.study_sessions.create!(position: 1, topic: "Second", minutes: 15)
    resumed = paused_course.learning_path.study_sessions.create!(position: 0, topic: "Back", minutes: 15)
    course.exams.create!(title: "Final", date: Date.new(2026, 10, 8))
    build_exam_period(
      starts_on: Date.new(2026, 10, 5), ends_on: Date.new(2026, 10, 9),
      break_ends_on: Date.new(2026, 10, 16), daily_minutes: 120,
      paused_course_ids: [ paused_course.id ]
    )

    assert_equal Date.new(2026, 10, 16), first.reload.scheduled_on
    assert_equal Date.new(2026, 10, 19), resumed.reload.scheduled_on
    assert_equal Date.new(2026, 10, 20), second.reload.scheduled_on
  end

  private
    def build_exam_period(attributes = {})
      @user.exam_periods.create!({
        starts_on: Date.new(2026, 10, 5),
        ends_on: Date.new(2026, 10, 10),
        break_ends_on: Date.new(2026, 10, 17),
        daily_minutes: 120,
        paused_course_ids: []
      }.merge(attributes))
    end

    def assert_final_batch_dates
      other = @user.courses.create!(name: "Unrelated course")
      path = other.learning_path
      path.update!(status: :ready)
      displaced = path.study_sessions.create!(position: 0, topic: "Other topic", minutes: 15)
      completed = path.study_sessions.create!(position: 1, topic: "Completed", minutes: 15, completed_at: 3.days.ago, scheduled_on: Date.new(2026, 10, 2))
      postponed = path.study_sessions.create!(position: 2, topic: "Postponed", minutes: 15, not_before: Date.new(2026, 10, 12))
      history = displaced.reload.schedule_history
      completed_history = completed.reload.schedule_history
      postponed_history = postponed.reload.schedule_history
      course = courses(:physics)
      course.exams.create!(title: "Exam", date: Date.new(2026, 10, 8))

      published = yield course

      assert_equal [Date.new(2026, 10, 5), Date.new(2026, 10, 6)], published.study_sessions.order(:position).pluck(:scheduled_on)
      assert_equal Date.new(2026, 10, 7), displaced.reload.scheduled_on
      assert_equal history.size + 1, displaced.schedule_history.size
      assert_equal({ "from" => "2026-10-05", "to" => "2026-10-07" }, displaced.schedule_history.last.except("at"))
      assert_equal Date.new(2026, 10, 5), displaced.original_scheduled_on
      assert_equal Date.new(2026, 10, 2), completed.reload.scheduled_on
      assert_equal completed_history, completed.schedule_history
      assert_equal Date.new(2026, 10, 12), postponed.reload.scheduled_on
      assert_equal postponed_history, postponed.schedule_history
    end
end
