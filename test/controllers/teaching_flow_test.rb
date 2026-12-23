require "test_helper"

class TeachingFlowTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.utc(2026, 10, 5, 12)
    sign_in_as users(:ada)
    @course = courses(:physics)
  end

  test "Nova sends lesson questions from the app side panel" do
    @course.sync_learning_path!
    path = @course.reload.learning_path
    path.generate!
    session = path.study_sessions.chronological.first
    lesson = session.create_lesson!(title: session.topic)
    lesson.generate!

    get lesson_path(lesson)
    assert_response :success
    assert_select "#app > #nova-panel", count: 1 do
      assert_select "form[action='#{lesson_nova_messages_path(lesson)}']"
      assert_select "button[data-action='nova#close']"
    end
    assert_select ".nova-launcher[aria-controls='nova-panel']", count: 1
    assert_select "#nova-panel[hidden]", count: 1
    post lesson_nova_messages_path(lesson), params: { nova_message: { request_text: "Explain this with an example", section_index: 0 } }
    assert_redirected_to lesson_path(lesson, anchor: "nova")
    lesson.nova_messages.last.generate!
    get lesson_path(lesson)
    assert_select "#nova-panel .chat-messages article", count: 1
    assert_includes response.body, "Explain this with an example"
    post lesson_share_path(lesson)
    get public_lesson_path(token: lesson.reload.share_token)
    assert_response :success
    assert_select ".nova-companion", count: 0
    assert_not_includes response.body, "Explain this with an example"
  end

  test "coursework becomes a persistent study path without a mission interview" do
    post course_learning_path_path(@course), params: { material_ids: [ materials(:physics_notes).id ] }
    assert_response :redirect
    finish_generation
    follow_redirect!
    assert_response :success
    assert @course.reload.learning_path.presentation_html.present?
    assert_includes response.body, "Draw force diagrams"
    assert_not_includes response.body, "What do you want to be able to do"
    get home_path
    assert_select "h1#page-title", "Today"
    assert_includes response.body, "Draw force diagrams"
  end
  test "scheduled topic opens a lesson and Nova revises only the selected section with undo" do
    post course_learning_path_path(@course)
    finish_generation
    get course_path(@course)
    document = Nokogiri::HTML(response.body)
    session_url = document.at_css("form[action*='study_sessions']")["action"]
    post session_url
    finish_generation
    follow_redirect!
    assert_select "h1", "Draw force diagrams"
    assert_includes response.body, "Ask Nova"
    lesson_url = request.path
    post "#{lesson_url}/nova_messages", params: { nova_message: { request_text: "Add more examples here", section_index: 0 } }
    finish_generation
    get lesson_url
    assert_includes response.body, "A second example"
    assert_includes response.body, "Check your understanding"
    post "#{lesson_url}/undo"
    follow_redirect!
    assert_not_includes response.body, "A second example"
    post "#{lesson_url}/nova_messages", params: { nova_message: { request_text: "Explain better", section_index: 0 } }
    finish_generation
    post "#{lesson_url}/undo"
    follow_redirect!
    assert_not_includes response.body, "A second example"
    get "#{lesson_url}/download"
    assert_response :success
    assert_includes response.headers["Content-Disposition"], ".html"
    assert_not_includes response.body, "<script"
  end

  test "exam dates update the calendar and completed sessions remain completed" do
    post course_learning_path_path(@course)
    finish_generation
    get home_path
    url = Nokogiri::HTML(response.body).at_css("form[action*='study_sessions']")["action"]
    id = url.split("/")[2]
    patch "/study_sessions/#{id}", params: { study_session: { completed: "1" } }
    post course_exams_path(@course), params: { exam: { title: "Midterm", date: "2026-10-06", topics: "forces" } }
    assert_response :redirect
    get course_path(@course)
    assert_includes response.body, "Midterm"
    get home_path
    assert_select ".path-node.is-done", text: /Done/
  end

  test "practice feedback and reveal context are preserved through submission" do
    post course_learning_path_path(@course)
    finish_generation
    get course_path(@course)
    start_url = Nokogiri::HTML(response.body).at_css("form[action*='study_sessions']")["action"]
    post start_url
    finish_generation
    follow_redirect!
    lesson_url = request.path
    post "#{lesson_url}/attempts", params: { attempt: { exercise_index: 0, response_text: "Gravity and normal force", submission_token: SecureRandom.uuid } }
    finish_generation
    get lesson_url
    assert_includes response.body, "Both forces are identified"
    assert_includes response.body, "Demonstrated"
    post "#{lesson_url}/reveal", params: { exercise_index: 0 }
    post "#{lesson_url}/attempts", params: { attempt: { exercise_index: 0, response_text: "Gravity and normal force", submission_token: SecureRandom.uuid } }
    finish_generation
    get lesson_url
    assert_includes response.body, "Answer was revealed"
    assert @course.learning_path.study_sessions.find_by!(position: 0, purpose: "learn").lesson.attempts.order(:id).last.revealed?
    get course_path(@course)
    assert_select ".study-records", count: 0
  end

  test "new coursework is proposed before changing the saved path" do
    post course_learning_path_path(@course)
    finish_generation
    post propose_course_learning_path_path(@course), params: { material_ids: [materials(:physics_notes).id] }
    finish_generation
    follow_redirect!
    assert_not_includes response.body, "Review coursework update"
    proposal = @course.learning_path.coursework_updates.order(:id).last
    assert_predicate proposal, :ready?
    assert_nil proposal.applied_at
    post apply_course_learning_path_path(@course)
    follow_redirect!
    assert_includes response.body, "Coursework update applied"
    assert_includes response.body, "Draw force diagrams"
  end

  test "manual apply of an oversized coursework update returns a friendly error" do
    post course_learning_path_path(@course)
    finish_generation
    path = @course.reload.learning_path
    huge = create_material(@course, filename: "huge.txt", content: "x", status: :ready)
    huge.material_chunks.create!(course: @course, content: "x" * (Summary::MAX_SOURCE_LENGTH + 1), position: 0)
    proposal = path.coursework_updates.create!(material_ids: [ huge.id ], automatic: false, status: :ready,
      milestones: [ { "title" => "Huge addition", "minutes" => 15 } ])

    post apply_course_learning_path_path(@course)

    assert_redirected_to course_path(@course)
    follow_redirect!
    assert_includes response.body, "Choose fewer materials for this update."
    assert_nil proposal.reload.applied_at
    assert_predicate proposal, :ready?
  end

  test "an internal lesson failure shows a friendly message instead of the raw exception" do
    lesson_url = open_first_lesson
    lesson = @course.reload.learning_path.study_sessions.find_by!(position: 0, purpose: "learn").lesson
    lesson.fail!(Faraday::ConnectionFailed.new("SQLite3::SQLException: no such table: private_internal"))

    get lesson_url

    assert_response :success
    assert_includes response.body, Generatable::GENERIC_ERROR_MESSAGE
    assert_not_includes response.body, "SQLite3::SQLException"
  end

  test "topic-only study paths publish researched resources and show their sources" do
    Ai::Research.with_adapter(Ai::Research::FakeAdapter.new) do
      post course_learning_path_path(@course), params: { topic: "Mechanics", from_topic: "1" }
      finish_generation
      follow_redirect!
      assert_response :success
      assert @course.reload.learning_path.presentation_html.present?
      get course_path(@course)
      assert_includes response.body, "University physics resource"
      assert_select "a[href='https://openstax.org/books/university-physics-volume-1/pages/5-introduction']"
    end
  end

  test "retired study path URLs lead home while concept map retries preserve lessons" do
    post course_learning_path_path(@course)
    finish_generation
    path = @course.learning_path.reload
    session_ids = path.study_sessions.ids

    [ {}, { "Turbo-Frame" => "learning_path_#{path.id}" } ].each do |headers|
      get course_learning_path_path(@course), headers: headers
      assert_redirected_to home_path
    end

    path.update!(presentation_html: nil, error_message: "We couldn’t draw your study map. Please retry.")
    post retry_course_learning_path_path(@course)
    assert_redirected_to course_path(@course)
    finish_generation
    assert path.reload.presentation_html.present?
    assert_nil path.error_message
    assert_equal session_ids.sort, path.study_sessions.ids.sort
  end

  test "users cannot redraw a saved study map" do
    post course_learning_path_path(@course)
    finish_generation
    path = @course.learning_path.reload
    saved_map = path.presentation_html
    get course_path(@course)
    assert_select "form[action='#{retry_course_learning_path_path(@course)}']", count: 0
    assert_no_enqueued_jobs do
      post retry_course_learning_path_path(@course)
    end
    assert_redirected_to course_path(@course)
    assert_equal saved_map, path.reload.presentation_html
  end

  test "sharing hides private learning data and can be revoked" do
    lesson_url = open_first_lesson
    @course.learning_records.create!(kind: "reported", insight: "PRIVATE LEARNING RECORD")
    post "#{lesson_url}/nova_messages", params: { nova_message: { request_text: "PRIVATE CONVERSATION", section_index: 0 } }
    finish_generation
    post "#{lesson_url}/share"
    follow_redirect!
    public_url = Nokogiri::HTML(response.body).at_css("a[href*='/lesson/s/']")["href"]
    get public_url
    assert_response :success
    assert_not_includes response.body, "PRIVATE CONVERSATION"
    assert_not_includes response.body, "PRIVATE LEARNING RECORD"
    delete "#{lesson_url}/share"
    get public_url
    assert_response :not_found
  end

  test "other students cannot read or modify a lesson or its path" do
    lesson_url = open_first_lesson
    sign_in_as users(:grace)
    get lesson_url
    assert_response :not_found
    post "#{lesson_url}/nova_messages", params: { nova_message: { request_text: "Change it", section_index: 0 } }
    assert_response :not_found
    get course_learning_path_path(@course)
    assert_response :not_found
    patch priority_course_learning_path_path(@course), params: { position: 0 }
    assert_response :not_found
  end

  test "an exam and saved practice outcome publish a visible review session" do
    lesson_url = open_first_lesson
    post course_exams_path(@course), params: { exam: { title: "Exam tomorrow", date: "2026-10-06", positions: [0] } }
    post "#{lesson_url}/attempts", params: { attempt: { exercise_index: 0, response_text: "Gravity and normal force", submission_token: SecureRandom.uuid } }
    finish_generation
    review = @course.reload.learning_path.study_sessions.find_by!(purpose: "review", position: 0)
    assert_equal "Draw force diagrams", review.topic
    get home_path
    assert_select "form.path-node button[aria-label*='Draw force diagrams']", text: /Review/
    assert_not_includes response.body, "cannot fit"
  end

  test "prioritizing a topic keeps its sources on the path and later Today navigation" do
    open_first_lesson
    patch priority_course_learning_path_path(@course), params: { position: 1 }
    assert_equal 1, @course.reload.learning_path.priority_position
    follow_redirect!
    assert_select ".path-now .path-from", text: /notes.txt/
    travel_to Time.utc(2026, 10, 6, 12)
    get home_path
    assert_includes response.body, "Draw force diagrams"
  end

  test "a superseded provider failure cannot cancel a requested retry" do
    post course_learning_path_path(@course)
    adapter = Class.new(Ai::Client::FakeAdapter) do
      def chat(**arguments)
        path = LearningPath.generating.first
        path.update!(updated_at: 11.minutes.ago)
        path.retry_later
        raise "Old provider failed"
      end
    end.new
    Ai::Client.with_adapter(adapter) do
      assert_raises(RuntimeError) { finish_generation }
    end
    get course_path(@course)
    assert_includes response.body, "Preparing your lessons."
    finish_generation
    get course_path(@course)
    assert_includes response.body, "Draw force diagrams"
  end

  private
    def finish_generation
      2.times { perform_enqueued_jobs }
    end

    def open_first_lesson
      post course_learning_path_path(@course)
      finish_generation
      get course_path(@course)
      post Nokogiri::HTML(response.body).at_css("form[action*='study_sessions']")["action"]
      finish_generation
      follow_redirect!
      request.path
    end
end
