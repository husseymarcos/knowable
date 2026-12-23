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

  test "a pending Nova message waits for its broadcast instead of polling the page" do
    message = @lesson.nova_messages.create!(base_revision: @revision, request_text: "Still thinking")

    get lesson_path(@lesson)

    assert_select "#nova-panel [data-controller~='refresh-frame']", count: 0
    assert_select "#nova-panel [data-refresh-frame-url-value]", count: 0
    assert_select "#nova-panel .nova-message#nova_message_#{message.id} .nova-working"
  end

  test "the page polls for feedback only while an answer is waiting, including one sent inside the frame" do
    frame = "turbo-frame##{ActionView::RecordIdentifier.dom_id(@lesson)}"
    get lesson_path(@lesson)
    assert_select "#{frame}[data-controller='refresh-frame'][data-refresh-frame-idle-value='true']"

    post lesson_attempts_path(@lesson), params: { attempt: { exercise_index: 0, response_text: "Gravity", submission_token: SecureRandom.uuid } }
    get lesson_path(@lesson), headers: { "Turbo-Frame" => ActionView::RecordIdentifier.dom_id(@lesson) }
    assert_select "#{frame}[data-controller='refresh-frame']"

    perform_enqueued_jobs
    get lesson_path(@lesson), headers: { "Turbo-Frame" => ActionView::RecordIdentifier.dom_id(@lesson) }
    assert_select "#{frame}[data-controller]", count: 0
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

  test "reader groups actions and offers private sharing with a copyable public link" do
    sharing_frame = ActionView::RecordIdentifier.dom_id(@lesson, :sharing)
    get lesson_path(@lesson)
    assert_select ".lesson-toolbar a[href='#nova']", count: 0
    assert_select ".topbar .lesson-tools button[popovertarget='lesson-actions'][aria-label]"
    assert_select ".topbar .lesson-tools > *", count: 2
    assert_select ".topbar #more, .topbar #options, #lesson .lesson-tools", count: 0
    assert_select "#lesson-actions[popover]" do
      assert_select "a[href=?]", download_lesson_path(@lesson)
      assert_select "a[href=?]", lesson_path(@lesson, anchor: "sources")
      assert_select "button[data-action='dialog#open']", text: "Report an issue"
      assert_select "button[data-action*='dialog#openShare']"
      assert_select "button[data-action='print#print']"
      assert_select "button[data-action*='nova#editLesson']"
    end
    assert_select "dialog[aria-labelledby='lesson-report-title'] form[action=?] textarea[required]", lesson_nova_messages_path(@lesson)
    assert_select "dialog[aria-labelledby='lesson-share-title']" do
      assert_select "turbo-frame##{sharing_frame} form[action=?]", lesson_share_path(@lesson)
      assert_select "input#lesson-share-url", count: 0
      assert_select ".lesson-share-privacy"
    end

    post lesson_share_path(@lesson), headers: { "Turbo-Frame" => sharing_frame }
    follow_redirect!(headers: { "Turbo-Frame" => sharing_frame })
    @lesson.reload
    assert_select "turbo-frame##{sharing_frame} #lesson-share-url[readonly][value=?]", public_lesson_url(token: @lesson.share_token)
    assert_select "button[data-copy-text-value=?]", public_lesson_url(token: @lesson.share_token)
    assert_select ".lesson-share-footer form input[name='_method'][value='delete']"
  end

  test "lesson arrows follow the current study path without completing sessions" do
    path = @lesson.study_session.learning_path
    previous = path.study_sessions.create!(topic: "Before this", position: -1, minutes: 15)
    following = path.study_sessions.create!(topic: "After this", position: 1, minutes: 15)
    previous_lesson = previous.create_lesson!(title: previous.topic)
    get lesson_path(@lesson)
    assert_select "a.lesson-previous[href=?]", lesson_path(previous_lesson)
    assert_select "a.lesson-previous span[data-icon='chevron-left']"
    assert_select "form[action=?] button.lesson-next", start_study_session_path(following)
    assert_nil @lesson.study_session.reload.completed_at

    get lesson_path(previous_lesson)
    assert_select "button.lesson-previous[disabled]"
    assert_select "a.lesson-next[href=?]", lesson_path(@lesson)
    assert_select "a.lesson-next span[data-icon='chevron-right']"
    get lesson_path(following.prepare_lesson!)
    assert_select "button.lesson-next[disabled]"
  end

  test "issue reports are saved in the current lesson conversation for Nova to review" do
    assert_difference "@lesson.nova_messages.count", 1 do
      post lesson_nova_messages_path(@lesson), params: { intent: "report", nova_message: { request_text: "The diagram has the wrong force." } }
    end
    report = @lesson.nova_messages.last
    assert_includes report.request_text, "I am reporting an issue"
    assert_includes report.request_text, "The diagram has the wrong force."
    assert_equal @revision, report.base_revision
    assert_redirected_to lesson_path(@lesson, anchor: "nova")
  end

  test "empty issue reports are rejected" do
    assert_no_difference "@lesson.nova_messages.count" do
      post lesson_nova_messages_path(@lesson), params: { intent: "report", nova_message: { request_text: " " } }
    end
  end

  test "lesson controls stay in Spanish in the reader, download and shared page" do
    @lesson.course.update!(language: "es")
    post lesson_share_path(@lesson)
    @lesson.reload
    [lesson_path(@lesson), download_lesson_path(@lesson), public_lesson_path(token: @lesson.share_token)].each do |url|
      get url
      assert_response :success
      assert_select "html[lang='es']"
      assert_select ".lesson-masthead p", text: /15 min/ unless url == download_lesson_path(@lesson)
      assert_select "#practice label", text: "Tu respuesta", count: 2
      assert_select "#reference h2", "Tu hoja de repaso"
      assert_select ".lesson-completion", text: /Tus respuestas ayudan a Nova/ if url == lesson_path(@lesson)
    end
  end

  test "switching between courses keeps each lesson language and preserves saved document language" do
    course = users(:ada).courses.create!(name: "Historia", language: "es")
    session = course.learning_path.study_sessions.create!(topic: "Causas de la revolución", position: 0, minutes: 15)
    spanish = session.create_lesson!(status: :ready, title: session.topic, language: "es", reference_html: @lesson.reference_html)
    revision = spanish.lesson_revisions.create!(html: @revision.html, exercises: @revision.exercises)
    spanish.update!(current_revision: revision)
    @lesson.update!(language: "en")

    [[spanish, "es", "Tu hoja de repaso"], [@lesson, "en", "Your reference sheet"], [spanish, "es", "Tu hoja de repaso"]].each do |lesson, language, label|
      get lesson_path(lesson)
      assert_response :success
      assert_select "html[lang=?]", language
      assert_select "#reference h2", label
      assert_not_includes response.body, "Translation missing"
      assert_equal :en, I18n.locale
    end
    course.update!(language: "en")
    get lesson_path(spanish)
    assert_select "html[lang='es']"
    assert_select "#reference h2", "Tu hoja de repaso"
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

  test "download is self contained with native offline practice and the same design" do
    get download_lesson_path(@lesson)
    assert_response :success
    assert_select "style", text: /lesson-masthead/
    assert_select "h1", text: "A force diagram", count: 1
    assert_select ".practice-task textarea", count: 2
    assert_select ".practice-explanation summary", count: 2
    assert_select "#reference .study-notes h2", "Remember"
    assert_select "script, link[rel='stylesheet'], form", count: 0
    assert_select "a[href=?]", lesson_url(@lesson), minimum: 1
    get reference_lesson_path(@lesson)
    assert_response :success
    assert_select "h1", text: "Force checklist", count: 1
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

  test "reference download is a standalone printable document without lesson practice" do
    get reference_lesson_path(@lesson)
    assert_select "a[href=?]", reference_lesson_path(@lesson, download: "1")
    assert_select "button[data-action='print#print']"
    get reference_lesson_path(@lesson, download: "1")
    assert_response :success
    assert_match /attachment.*reference.html/, response.headers["Content-Disposition"]
    assert_select ".reference-studio h1", "Force checklist"
    assert_select "style", text: /@page/
    assert_select "script, link[rel='stylesheet'], form, #practice, .app-sidebar", count: 0
    @lesson.update!(status: :pending)
    get reference_lesson_path(@lesson, download: "1")
    assert_response :conflict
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
    assert_select "#lesson-sources a[href=?]", material_url(material)
    assert_select ".lesson-source-snapshot", text: /Original force explanation/
    assert_select ".lesson-source-snapshot", text: /Newer course notes/, count: 0
    assert_select ".lesson-source-snapshot script", count: 0
  end

  private
    # A generated lesson records the coursework it came from; the reader links its
    # citations from those references rather than from the course's current files.
    def record_references(material)
      @lesson.update!(source_references: [ { "material_id" => material.id, "filename" => material.filename } ])
    end
end
