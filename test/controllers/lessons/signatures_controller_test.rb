require "test_helper"

class Lessons::SignaturesControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as users(:ada)
    path = courses(:physics).learning_path || courses(:physics).create_learning_path!
    path.update!(status: :ready, source_notes: "notes.txt")
    session = path.study_sessions.create!(topic: "Identify forces", position: 0, minutes: 15)
    @lesson = session.create_lesson!(status: :ready, title: session.topic)
    html = "<article><h1>A force diagram</h1><section><h2>Choose the object</h2><p>Draw only the forces on that object.</p></section></article>"
    @revision = @lesson.lesson_revisions.create!(html: html, exercises: [
      { "question" => "What forces act on the book?", "answer" => "Gravity and the normal force." },
      { "question" => "What changes when the table is removed?", "answer" => "The normal force is gone." }
    ])
    @lesson.update!(current_revision: @revision)
    @attempt = Lesson::Practice.new(@lesson).submit(exercise_index: 0, response_text: "Contact", submission_token: SecureRandom.uuid)
  end

  test "signature is stable while nothing changes" do
    first = signature

    assert_match(/\A\h{64}\z/, first)
    assert_equal first, signature
  end

  test "signature changes when an attempt finishes generating" do
    first = signature

    @attempt.update!(status: :ready, outcome: "correct")

    assert_not_equal first, signature
  end

  test "signature changes when an attempt errors" do
    first = signature

    @attempt.update!(status: :error, error_message: "Generation failed")

    assert_not_equal first, signature
  end

  test "signature changes when an exercise is revealed" do
    first = signature

    @lesson.exercise_reveals.create!(exercise_digest: ExerciseReveal.digest(@revision.exercises[0]))

    assert_not_equal first, signature
  end

  test "signature changes when the current revision is repointed" do
    first = signature
    revision = @lesson.lesson_revisions.create!(html: @revision.html, exercises: @revision.exercises)

    @lesson.update!(current_revision: revision)

    assert_not_equal first, signature
  end

  test "signature matches the practice baseline fed from the loaded attempts" do
    @lesson.exercise_reveals.create!(exercise_digest: ExerciseReveal.digest(@revision.exercises[0]))

    assert_equal Lesson::Practice.new(Lesson.find(@lesson.id)).signature, signature
  end

  test "signature reads the lesson and attempts and reveals in one query" do
    assert_queries_match(/FROM "(lessons|attempts|exercise_reveals)"/, count: 1) { signature }
  end

  test "the pending lesson frame is wired with the signature poll and its rendered signature" do
    get lesson_path(@lesson)

    assert_response :success
    assert_select "turbo-frame[data-refresh-frame-signature-url-value=?]", lesson_signature_path(@lesson)
    assert_includes response.body, Lesson::Practice.new(Lesson.find(@lesson.id)).signature
  end

  test "a lesson with nothing in flight carries no signature poll" do
    @attempt.update!(status: :ready, outcome: "correct")

    get lesson_path(@lesson)

    assert_response :success
    assert_select "turbo-frame[data-refresh-frame-signature-url-value]", count: 0
  end

  test "a pending lesson with no current revision still signs from the practice baseline" do
    @lesson.update!(status: :pending, current_revision: nil)

    assert_equal Lesson::Practice.new(Lesson.find(@lesson.id)).signature, signature
  end

  test "another user's lesson is a 404" do
    get lesson_signature_path(create_ready_lesson(courses(:compilers))), as: :json

    assert_response :not_found
  end

  test "a missing lesson is a 404" do
    get lesson_signature_path(999_999), as: :json

    assert_response :not_found
  end

  private
    def signature(lesson = @lesson)
      get lesson_signature_path(lesson), as: :json
      assert_response :success
      JSON.parse(response.body).fetch("signature")
    end
end
