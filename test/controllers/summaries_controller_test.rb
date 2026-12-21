require "test_helper"

class SummariesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @course = courses(:physics)
    sign_in_as users(:ada)
  end

  test "summary reader and shared page use the saved document language" do
    summary = summaries(:physics_summary)
    summary.update!(language: "es", shared_at: Time.current)
    @course.update!(language: "en")
    [summary_path(summary), share_path(summary.share_token)].each do |url|
      get url
      assert_response :success
      assert_select "html[lang='es']"
      assert_select ".summary-masthead-label", text: /Documento de estudio/
      assert_select ".summary-outline summary", "En esta página"
      assert_select ".translation_missing", count: 0
    end
    summary.update!(language: "en")
    get summary_path(summary)
    assert_select "html[lang='en']"
    assert_select ".summary-masthead-label", text: /Study document/
    assert_select ".summary-outline summary", "On this page"
    assert_equal :en, I18n.locale
  end

  test "retired summary creation redirects to the course without creating documents" do
    get new_course_summary_path(@course)
    assert_redirected_to @course
    assert_no_difference -> { @course.summaries.count } do
      post course_summaries_path(@course), params: { material_ids: [materials(:physics_notes).id], extra_request: "Motion" }
    end
    assert_redirected_to @course
  end

  test "empty course summary library redirects to the course" do
    @course.summaries.destroy_all

    get course_summaries_path(@course)

    assert_redirected_to @course
  end

  test "course summary library renders existing summaries" do
    get course_summaries_path(@course)

    assert_response :success
    assert_includes response.body, summaries(:physics_summary).title
  end

  test "owner can open a summary with a numeric chart" do
    summary = summaries(:physics_summary)
    summary.update!(content: {
      "sections" => [ { "heading" => "Enrollment", "blocks" => [ { "kind" => "bar_chart", "title" => "Students", "body" => [], "entries" => [ { "label" => "2026", "detail" => "120" } ] } ] } ],
      "sources" => []
    })

    get summary_path(summary)

    assert_response :success
    assert_select "figure h3", text: "Students"
    assert_select "meter[aria-label='2026'][min='0'][max='120.0'][value='120.0']"
    assert_select ".summary-chart-measure span", text: "120"
  end

  test "owner sees a waiting state while a summary is being generated" do
    summary = @course.summaries.create!(source_material_ids: [ materials(:physics_notes).id ])

    get summary_path(summary)

    assert_response :success
    assert_includes response.body, "Preparing document"
    assert_select "body.app-page"
    assert_select "body.reading-shell", count: 0
    assert_not_includes response.body, "Content missing"
  end

  test "another user's summary is not found" do
    summary = courses(:compilers).summaries.new(title: "Parsing", status: :ready)
    summary.save!(validate: false)

    get summary_path(summary)

    assert_response :not_found
  end

  test "deleting a summary returns to its course" do
    summary = summaries(:physics_summary)

    assert_difference -> { Summary.count }, -1 do
      delete summary_path(summary)
    end

    assert_redirected_to @course
  end
end
