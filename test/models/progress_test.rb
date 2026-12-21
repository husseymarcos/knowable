require "test_helper"

class ProgressTest < ActiveSupport::TestCase
  setup do
    @user = users(:ada)
    @course = courses(:physics)
    @path = @course.create_learning_path!(status: :ready, material_ids: [])
    @today = Date.current
  end

  test "the next session is the first unfinished topic in plan order with unscheduled topics last" do
    later = session_at(id: 1, position: 0, scheduled_on: @today + 2)
    unscheduled = session_at(id: 2, position: 1, scheduled_on: nil)
    sooner = session_at(id: 3, position: 2, scheduled_on: @today)
    sessions = [ later, unscheduled, sooner ]

    assert_equal sooner, progress_of(sessions).next_session

    sooner.completed_at = Time.current
    assert_equal later, progress_of(sessions).next_session

    later.completed_at = Time.current
    assert_equal unscheduled, progress_of(sessions).next_session

    unscheduled.completed_at = Time.current
    assert_nil progress_of(sessions).next_session
  end

  test "counts lessons and minutes left" do
    sessions = 5.times.map { |position| session_at(id: position + 1, position: position, scheduled_on: @today + position) }
    sessions.first.completed_at = Time.current

    progress = progress_of(sessions)

    assert_equal 5, progress.total
    assert_equal 1, progress.completed
    assert_equal 4, progress.remaining
    assert_equal 60, progress.minutes_remaining
    assert_equal 20, progress.percent
    assert progress.started?
    refute progress.all_completed?

    sessions.drop(1).each { |session| session.completed_at = Time.current }
    assert progress_of(sessions).all_completed?
    assert_equal :completed, progress_of(sessions).state
  end

  test "the state follows the plan, then the sessions, then the coursework" do
    assert_equal :needs_coursework, progress_of([], has_materials: false).state
    assert_equal :waiting, progress_of([], has_materials: true).state
    assert_equal :active, progress_of([ session_at(id: 1, position: 0, scheduled_on: @today) ]).state

    @path.update!(status: :error, error_message: "Generation failed")
    assert_equal :error, progress_of([ session_at(id: 1, position: 0, scheduled_on: @today) ]).state

    @path.update!(status: :generating, material_ids: [ materials(:physics_notes).id ])
    assert_equal :preparing, progress_of([], has_materials: true).state
  end

  test "the next exam is the earliest from today on" do
    past = @course.exams.create!(title: "Past", date: @today - 1)
    soon = @course.exams.create!(title: "Soon", date: @today)
    @course.exams.create!(title: "Later", date: @today + 5)

    progress = Progress.of(@course, sessions: [], has_materials: false, exams: [ past, *@course.exams.reload ], today: @today)

    assert_equal soon, progress.next_exam
  end

  test "for_courses answers what each course's loaded sessions would" do
    first = @path.study_sessions.create!(topic: "Forces", position: 0, minutes: 15)
    second = @path.study_sessions.create!(topic: "Momentum", position: 1, minutes: 20)
    @path.study_sessions.create!(topic: "Energy", position: 2, minutes: 25)
    first.update!(completed_at: Time.current)
    second.update_columns(scheduled_on: nil)
    exam = @course.exams.create!(title: "Midterm", date: @today + 3)
    empty = @user.courses.create!(name: "Empty")

    batch = Progress.for_courses(@user.courses.includes(:learning_path), today: @today)
    loaded = Progress.of(@course, sessions: @path.study_sessions.reload.to_a, has_materials: true, exams: [ exam ], today: @today)
    progress = batch.fetch(@course)

    assert_equal [ loaded.total, loaded.completed, loaded.minutes_remaining, loaded.next_session, loaded.next_exam, loaded.state ],
      [ progress.total, progress.completed, progress.minutes_remaining, progress.next_session, progress.next_exam, progress.state ]
    assert_equal [ 3, 1, 45 ], [ progress.total, progress.completed, progress.minutes_remaining ]
    assert_equal exam, progress.next_exam
    assert_equal 0, batch.fetch(empty).total
    assert_nil batch.fetch(empty).next_exam
  end

  private
    def progress_of(sessions, has_materials: true)
      Progress.of(@course, sessions: sessions, has_materials: has_materials, exams: [], today: @today)
    end

    def session_at(id:, position:, scheduled_on:)
      StudySession.new(id: id, position: position, topic: "Topic #{position}", minutes: 15, scheduled_on: scheduled_on)
    end
end
