require "test_helper"

class Lesson::PracticeTest < ActiveSupport::TestCase
  setup do
    path = courses(:physics).create_learning_path!(status: :ready)
    session = path.study_sessions.create!(topic: "Forces", position: 0, minutes: 15)
    @lesson = session.create_lesson!(title: "Forces", status: :ready)
    @revision = @lesson.lesson_revisions.create!(html: "<article><h1>Forces</h1></article>", exercises: [
      { "question" => "What supports a book?", "answer" => "The normal force." },
      { "question" => "What pulls it down?", "answer" => "Gravity." }
    ])
    @lesson.update!(current_revision: @revision)
    @practice = Lesson::Practice.new(@lesson)
  end

  test "practice keeps revision history separate while reveal context follows unchanged exercises" do
    @practice.reveal!(1)
    first = @practice.submit(response(exercise_index: 1))
    assert first.revealed?
    assert @practice.in_flight?
    assert @practice.tasks.last.active

    revision = @lesson.lesson_revisions.create!(previous_revision: @revision, html: @revision.html, exercises: @revision.exercises)
    @lesson.update!(current_revision: revision)
    tasks = @practice.tasks(active_index: "1")
    assert_equal [first], @practice.earlier_attempts
    assert tasks.all? { |task| task.attempts.empty? }
    assert tasks.last.revealed
    assert tasks.last.active
    assert @practice.tasks(active_index: "999").first.active

    second = @practice.submit(response(exercise_index: 1))
    assert_equal revision, second.lesson_revision
    assert second.revealed?
    assert_equal [second], @practice.tasks.last.attempts
    assert_no_difference "LearningRecord.count" do
      second.generate!
    end
  end

  test "practice state preloads previous attempts used by follow-up history" do
    first = @practice.submit(response)
    first.update!(status: :ready, outcome: "needs_practice", follow_up: { "question" => "Which interaction?", "answer" => "Contact." })
    follow_up = @practice.submit(response(previous_attempt_id: first.id))
    @lesson.update!(current_revision: @lesson.lesson_revisions.create!(html: @revision.html, exercises: @revision.exercises))

    practice = Lesson::Practice.new(@lesson)
    earlier = practice.earlier_attempts
    assert_equal [ first, follow_up ], earlier

    queries = []
    callback = ->(*, payload) { queries << payload[:sql] if payload[:sql].start_with?("SELECT") }
    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") do
      assert_equal first.follow_up, earlier.last.exercise
      assert_equal first, earlier.last.previous_attempt
    end
    assert_empty queries
  end

  test "submission validates follow-ups and keeps retries idempotent" do
    first = @practice.submit(response)
    first.update!(status: :ready, outcome: "needs_practice", follow_up: { "question" => "Which interaction?", "answer" => "Contact." })
    assert @practice.tasks.first.follow_up?
    token = SecureRandom.uuid
    second = @practice.submit(response(previous_attempt_id: first.id, submission_token: token))
    assert_equal first.follow_up, second.exercise
    assert_equal [first], @practice.tasks.first.history
    assert_no_difference "Attempt.count" do
      assert_equal second, @practice.submit(response(previous_attempt_id: first.id, submission_token: token))
      assert_raises(Lesson::Practice::InvalidFollowUp) { @practice.submit(response(previous_attempt_id: first.id, exercise_index: 1)) }
      @lesson.update!(current_revision: @lesson.lesson_revisions.create!(html: @revision.html, exercises: @revision.exercises))
      assert_raises(Lesson::Practice::InvalidFollowUp) { @practice.submit(response(previous_attempt_id: first.id)) }
    end
  end

  test "reveal and submission require a ready lesson and reveal rejects invalid indices" do
    ["invalid", nil, -1, 2].each do |index|
      assert_raises(Lesson::Practice::InvalidExercise) { @practice.reveal!(index) }
    end
    @lesson.update!(status: :generating)
    assert_no_difference ["Attempt.count", "ExerciseReveal.count"] do
      assert_raises(Lesson::Practice::NotReady) { @practice.submit(response) }
      assert_raises(Lesson::Practice::NotReady) { @practice.reveal!(0) }
    end
  end

  private
    def response(**attributes)
      { exercise_index: 0, response_text: "Contact", submission_token: SecureRandom.uuid }.merge(attributes)
    end
end
