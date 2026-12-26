require "test_helper"

class LessonReaderTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as users(:ada)
    path = courses(:physics).learning_path || courses(:physics).create_learning_path!
    path.update!(status: :ready, source_notes: "notes.txt")
    session = path.study_sessions.create!(topic: "Identify forces on one object", position: 0, minutes: 15)
    @lesson = session.create_lesson!(status: :ready, title: session.topic)
    html = "<article><h1>A force diagram</h1><section><h2>Choose the object</h2><p>Draw only the forces on that object.</p><aside><p>Motion is not a force.</p></aside></section><section><h2>Work an example</h2><p>A book on a table has two forces. Source: notes.txt.</p><details><summary>Predict the forces</summary><p>Gravity and the normal force.</p></details></section></article>"
    @revision = @lesson.lesson_revisions.create!(html: html, exercises: [
      { "question" => "What forces act on the book?", "answer" => "Gravity and the normal force." },
      { "question" => "What changes when the table is removed?", "answer" => "The normal force is gone." }
    ])
    @lesson.update!(current_revision: @revision, reference_html: "<article><h1>Force checklist</h1><section><h2>Remember</h2><p>Object, interactions, forces.</p></section></article>")
  end

  test "a lesson read again keeps its place among those finished before and after it" do
    travel_to Time.utc(2026, 10, 6, 12)
    others = %w[First Second Before After].map { |topic| create_ready_lesson(topic: topic) }
    [ *others.first(3), @lesson, others.last ].each_with_index { |lesson, index| lesson.study_session.update!(completed_at: index.minutes.from_now) }
    order = -> { css_select(".path-node b, .path-panel h1").map { |node| node.text.strip } }

    travel 5.minutes
    get lesson_path(@lesson)
    assert_equal [ "First", "Second", "Before", "A force diagram", "After" ], order.call

    travel 1.day
    get lesson_path(@lesson)
    assert_equal [ "Second", "Before", "A force diagram", "After" ], order.call
  end

  test "page citations keep the current host and authenticated session" do
    host! "127.0.0.1:3000"
    sign_in_as users(:ada)
    material = create_material(courses(:physics), filename: "notes.pdf")
    record_references(material)
    @revision.update!(html: "<article><h1>Notes</h1><section><h2>Motion</h2><p>notes.pdf, p. 2</p></section></article>")

    get lesson_path(@lesson)
    link = Nokogiri::HTML5.parse(response.body).at_css("#explanation a.text-link")
    assert_equal "http://127.0.0.1:3000#{material_path(material, page: 2)}", link["href"]

    get link["href"]
    assert_response :redirect
    assert_match %r{/rails/active_storage/blobs/redirect/}, response.location
    assert_equal "page=2", URI.parse(response.location).fragment
  end

  test "citations link to the PDF page in lessons references downloads and shared pages" do
    material = create_material(courses(:physics), filename: "antiqua_et_nova.pdf")
    record_references(material)
    html = "<article><h1>Idea central</h1><section><h2>IA</h2><p>Según antiqua_et_nova.pdf (antiqua_et_nova.pdf, p. 2).</p></section></article>"
    @revision.update!(html:)
    @lesson.update!(reference_html: html)
    post lesson_share_path(@lesson)
    @lesson.reload
    url = material_url(material, page: 2)

    [lesson_path(@lesson), reference_lesson_path(@lesson), download_lesson_path(@lesson), public_lesson_path(token: @lesson.share_token)].each do |path|
      get path
      assert_response :success
      assert_select '.study-notes a.text-link[href=?][target="_blank"][title=?]', url, "antiqua_et_nova.pdf", text: "Antiqua et nova, p. 2", minimum: 1
      assert_select '.study-notes a[data-turbo="false"]', minimum: 2
    end
  end

  test "revealing a later task reopens that task and preserves assisted practice" do
    post reveal_lesson_path(@lesson), params: { exercise_index: 1 }
    follow_redirect!
    assert_select "#exercise-1[open] .practice-explanation", text: /The normal force is gone/
    assert_select "#exercise-0[open]", count: 0
    assert @lesson.exercise_reveals.exists?(exercise_digest: ExerciseReveal.digest(@revision.exercises[1]))
    assert_select "#exercise-0 .practice-explanation", count: 0

    post lesson_attempts_path(@lesson), params: { attempt: { exercise_index: 1, response_text: "No normal force", submission_token: SecureRandom.uuid } }
    perform_enqueued_jobs
    follow_redirect!
    assert_select "#exercise-1[open] .practice-feedback", text: /Answer was revealed/
    assert_select "#exercise-1 .practice-feedback", text: /No normal force/
    assert_select "#exercise-1 textarea", count: 0
    assert_select "#exercise-1 .lesson-explain-back button[data-action='nova#explainBack']"
  end

  test "feedback follows a reasoning gap with a new task and assesses its own answer" do
    post lesson_attempts_path(@lesson), params: { attempt: { exercise_index: 0, response_text: "Only gravity", submission_token: SecureRandom.uuid } }
    first = @lesson.attempts.last
    adapter = Class.new(Ai::Client::FakeAdapter) do
      def chat(**arguments)
        return super unless arguments[:instructions].start_with?("TEACH_FEEDBACK")
        { "outcome" => "needs_practice", "feedback" => "What interaction stops the book falling?", "insight" => "Omitted the contact force.", "follow_up" => { "question" => "What force disappears when the table is removed?", "answer" => "The normal force disappears." } }.to_json
      end
    end.new
    Ai::Client.with_adapter(adapter) { first.generate! }
    get lesson_path(@lesson)
    assert_select "#exercise-0 .practice-follow-up", text: /What force disappears/
    assert_select "#exercise-0 input[name='attempt[previous_attempt_id]'][value=?]", first.id
    assert_select "#exercise-0 textarea", text: ""
    assert_not_includes response.body, "The normal force disappears."

    token = SecureRandom.uuid
    post lesson_attempts_path(@lesson), params: { attempt: { exercise_index: 0, previous_attempt_id: first.id, response_text: "The normal force", submission_token: token } }
    second = @lesson.attempts.last
    assert_equal first.follow_up, second.exercise
    assert_equal first.id, second.previous_attempt_id
    captured = []
    adapter = Class.new(Ai::Client::FakeAdapter) do
      define_method(:chat) { |**arguments| captured << arguments; super(**arguments) }
    end.new
    Ai::Client.with_adapter(adapter) { second.generate! }
    request = captured.find { |entry| entry[:instructions].start_with?("TEACH_FEEDBACK") }
    assert_includes request[:prompt], "Expected reasoning: The normal force disappears."
    assert_includes request[:prompt], "Only gravity"
    get lesson_path(@lesson)
    assert_select "#exercise-0 .practice-history .practice-feedback", count: 1
    assert_select "#exercise-0 a[href=?]", lesson_path(@lesson, exercise_index: 1, anchor: "exercise-1")
    assert_no_difference "Attempt.count" do
      post lesson_attempts_path(@lesson), params: { attempt: { exercise_index: 0, previous_attempt_id: first.id, response_text: "The normal force", submission_token: token } }
    end
    assert_no_difference "Attempt.count" do
      post lesson_attempts_path(@lesson), params: { attempt: { exercise_index: 1, previous_attempt_id: first.id, response_text: "Answer", submission_token: SecureRandom.uuid } }
    end
    assert_response :unprocessable_content
    @lesson.destroy!
    assert_not Attempt.exists?(first.id)
    assert_not Attempt.exists?(second.id)
  end

  test "follow-up answers retain assisted status from a revealed parent" do
    first = @lesson.attempts.create!(lesson_revision: @revision, exercise_index: 0, response_text: "Gravity", submission_token: SecureRandom.uuid, revealed: true, status: :ready, outcome: "needs_practice", follow_up: { "question" => "What supports the book?", "answer" => "Normal force." })
    post lesson_attempts_path(@lesson), params: { attempt: { exercise_index: 0, previous_attempt_id: first.id, response_text: "Normal force", submission_token: SecureRandom.uuid } }
    follow_up = @lesson.attempts.last
    assert follow_up.revealed?
    assert_no_difference "LearningRecord.count" do
      follow_up.generate!
    end
    other = @lesson.study_session.learning_path.study_sessions.create!(topic: "Other lesson", position: 1, minutes: 10).create_lesson!(title: "Other lesson", status: :ready, current_revision: @revision)
    post lesson_attempts_path(other), params: { attempt: { exercise_index: 0, previous_attempt_id: first.id, response_text: "Normal force", submission_token: SecureRandom.uuid } }
    assert_response :not_found
  end

  test "completion stays inside the lesson and records participation once" do
    following = @lesson.study_session.learning_path.study_sessions.create!(topic: "After this", position: 1, minutes: 15)
    get lesson_path(@lesson)
    assert_select ".lesson-completion form[action=?]", study_session_path(@lesson.study_session, study_session: { completed: "1" }, return_to: "lesson")
    patch study_session_path(@lesson.study_session), params: { study_session: { completed: "1" }, return_to: "lesson" }
    assert_redirected_to lesson_path(@lesson, anchor: "practice")
    completed_at = @lesson.study_session.reload.completed_at
    assert completed_at.present?
    follow_redirect!
    assert_select ".lesson-completed", text: /Session completed/
    assert_select ".lesson-completed form[action=?]", start_study_session_path(following)
    assert_select ".lesson-completed a[href=?]", home_path
    assert_no_difference "LearningRecord.count" do
      patch study_session_path(@lesson.study_session), params: { study_session: { completed: "1" }, return_to: "lesson" }
    end
    assert_equal completed_at, @lesson.study_session.reload.completed_at
  end

  test "shared lesson exposes practice and reference without private conversations" do
    @lesson.nova_messages.create!(base_revision: @revision, status: :ready, request_text: "PRIVATE QUESTION", answer: "PRIVATE ANSWER")
    post lesson_share_path(@lesson)
    @lesson.reload
    get public_lesson_path(token: @lesson.share_token)
    assert_response :success
    assert_select ".lesson-masthead h1", "A force diagram"
    assert_select ".practice-task textarea", count: 2
    assert_select "#reference .study-notes h2", "Remember"
    assert_not_includes response.body, "PRIVATE QUESTION"
    assert_not_includes response.body, "PRIVATE ANSWER"
    assert_select "a[href=?]", reference_lesson_path(@lesson), count: 0
  end
  test "source check shows saved context safely and keeps reports in the lesson" do
    material = create_material(@lesson.course, filename: "original.txt")
    record_references(material)
    @lesson.update!(source_notes: "Source: original.txt\nOriginal force explanation. <script>alert('unsafe')</script>")
    @lesson.study_session.learning_path.update!(source_notes: "Newer course notes")

    get lesson_path(@lesson)

    assert_select ".lesson-source-check button[data-action='dialog#openReport'][aria-controls='lesson-report']"
    assert_select "#lesson-report form[action=?]", lesson_nova_messages_path(@lesson)
    # The snapshot is lazy: the default open carries only the collapsed shell,
    # a frame to fill on first expand, and the no-JS link to the same content.
    assert_select "#lesson-sources turbo-frame#lesson-sources-snapshot"
    assert_select "a[href=?]", lesson_path(@lesson, sources: 1)
    assert_not_includes response.body, "Original force explanation"
    assert_select ".lesson-source-snapshot", count: 0

    get lesson_path(@lesson, sources: 1)

    assert_select "#lesson-sources a[href=?]", material_url(material)
    assert_select ".lesson-source-snapshot", text: /Original force explanation/
    assert_select ".lesson-source-snapshot", text: /Newer course notes/, count: 0
    assert_select ".lesson-source-snapshot script", count: 0
    assert_not_includes response.body, "<script>alert('unsafe')</script>"

    get lesson_path(@lesson, sources: 1), headers: { "Turbo-Frame" => "lesson-sources-snapshot" }

    assert_select "#lesson-sources a[href=?]", material_url(material)
    assert_select ".lesson-source-snapshot", text: /Original force explanation/
    assert_select ".lesson-source-snapshot script", count: 0
  end

  private
    # A generated lesson records the coursework it came from; the reader links its
    # citations from those references rather than from the course's current files.
    def record_references(material)
      @lesson.update!(source_references: [ { "material_id" => material.id, "filename" => material.filename } ])
    end
end
