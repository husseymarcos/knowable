require "test_helper"

class SeoTest < ActionDispatch::IntegrationTest
  test "www host permanently redirects to the apex domain preserving path and query" do
    host! "www.knowablestudy.com"

    [
      [ root_path, nil, "https://knowablestudy.com/" ],
      [ pricing_path, { utm_source: "campaign" }, "https://knowablestudy.com/pricing?utm_source=campaign" ],
      [ sample_lesson_path(topic: "big-o"), { ref: "nav" }, "https://knowablestudy.com/samples/lessons/big-o?ref=nav" ]
    ].each do |path, params, expected|
      get path, params: params

      assert_response :moved_permanently
      assert_redirected_to expected
    end
  end

  test "indexable public pages normalize canonical and social URLs across hosts and query strings" do
    host! "preview.example.com"
    indexable_paths = [
      root_path,
      pricing_path,
      lecture_slides_to_study_plan_path,
      exam_study_plan_maker_path,
      compare_gemini_notebook_path,
      compare_studyfetch_path,
      *SampleLesson.all.map { |lesson| sample_lesson_path(topic: lesson.fetch("slug")) }
    ]

    indexable_paths.each do |path|
      get path, params: { utm_source: "campaign", q: "notes" }

      assert_response :success
      assert_select "link[rel=canonical][href=?]", "https://knowablestudy.com#{path}", count: 1
      assert_select "meta[property='og:url'][content=?]", "https://knowablestudy.com#{path}", count: 1
      assert_select "meta[property='og:image'][content=?]", "https://knowablestudy.com/og.png", count: 1
      assert_select "meta[name=robots][content*='noindex']", count: 0
    end
  end

  test "FAQ structured data matches the questions and answers on the page" do
    [ lecture_slides_to_study_plan_path, exam_study_plan_maker_path, compare_gemini_notebook_path, compare_studyfetch_path ].each do |path|
      get path

      assert_response :success
      visible = css_select("main").text.squish
      faq = parse_json_ld.fetch("@graph").find { |node| node.fetch("@type") == "FAQPage" }
      faq.fetch("mainEntity").each do |question|
        assert_includes visible, question.fetch("name")
        assert_includes visible, question.dig("acceptedAnswer", "text")
      end
    end
  end

  test "public content pages link signed-in students back to Today" do
    sign_in_as users(:ada)
    get compare_studyfetch_path

    assert_select ".lp-header a[href=?]", home_path, text: "Back to studying"
    assert_select ".lp-header a[href=?]", login_path, count: 0
  end

  test "comparison pages show the date their facts were checked and publish it" do
    [ compare_gemini_notebook_path, compare_studyfetch_path ].each do |path|
      get path

      date = PublicSeo.page_for(path).updated_on.iso8601
      assert_select "h1", count: 1
      assert_select "main time[datetime=?]", date, count: 1
      assert_equal date, parse_json_ld.fetch("@graph").first.fetch("dateModified")

      get sitemap_path
      entry = Nokogiri::XML(response.body).remove_namespaces!.xpath("//url").find { |url| url.at("loc").text.end_with?(path) }
      assert_equal date, entry.at("lastmod").text
    end
  end

  test "llms.txt lists every sitemap URL with current limits and no redirected pages" do
    get sitemap_path
    urls = Nokogiri::XML(response.body).remove_namespaces!.xpath("//loc").map(&:text)

    get llms_path
    assert_response :success
    assert_equal "text/plain", response.media_type
    urls.each { |url| assert_includes response.body, url }
    assert_not_includes response.body, "pdf-summarizer"
    assert_not_includes response.body, "study-guide-maker"
    assert_includes response.body, "up to 10 files"
    assert_includes response.body, "$8 USD a month"
  end

  test "curated sample lessons are indexable with SEO metadata and LearningResource JSON-LD" do
    SampleLesson.all.each do |lesson|
      path = sample_lesson_path(topic: lesson.fetch("slug"))
      get path

      assert_response :success
      assert_select "meta[name=robots][content*='noindex']", count: 0
      assert_select "title", text: lesson.fetch("seo_title"), count: 1
      assert_select "meta[name=description][content=?]", lesson.fetch("seo_description"), count: 1
      assert_select "link[rel=canonical][href=?]", "https://knowablestudy.com#{path}", count: 1

      ld = parse_json_ld
      assert_equal "LearningResource", ld.fetch("@type")
      assert_equal "https://knowablestudy.com#{path}", ld.fetch("url")
      assert_equal true, ld.fetch("isAccessibleForFree")
      assert_equal lesson.fetch("subject"), ld.fetch("about")
    end
  end

  test "account and private pages request no indexing" do
    [ login_path, signup_path, new_password_reset_path, privacy_path, sample_summary_path ].each do |path|
      get path

      assert_response :success
      assert_select "meta[name=robots][content='noindex,follow']", count: 1
    end

    sign_in_as users(:ada)
    [ home_path, settings_path, summary_path(summaries(:physics_summary)) ].each do |path|
      get path

      assert_response :success
      assert_select "meta[name=robots][content='noindex,follow']", count: 1
    end
  end

  test "user-shared summaries and shared lessons request no indexing" do
    summary = summaries(:physics_summary)
    summary.share!
    summary_share_url = share_path(summary.share_token)

    get summary_share_url
    assert_response :success
    assert_select "meta[name=robots][content='noindex,follow']", count: 1
    assert_select "link[rel=canonical][href=?]", "https://knowablestudy.com#{summary_share_url}"

    sign_in_as users(:ada)
    get summary_share_url
    assert_response :success
    assert_select "meta[name=robots][content='noindex,follow']", count: 1

    lesson = create_ready_lesson(topic: "Shared SEO lesson", shared: true)
    lesson_share_url = public_lesson_path(token: lesson.share_token)

    delete session_path
    get lesson_share_url
    assert_response :success
    assert_select "meta[name=robots][content='noindex,follow']", count: 1
    assert_select "link[rel=canonical][href=?]", "https://knowablestudy.com#{lesson_share_url}"
  end

  test "sitemap contains only canonical indexable public pages and curated sample lessons" do
    shared_summary = summaries(:physics_summary)
    shared_summary.share!
    shared_lesson = create_ready_lesson(topic: "Shared SEO lesson", shared: true)

    host! "preview.example.com"
    get sitemap_path, params: { utm_source: "campaign" }

    assert_response :success
    assert_equal "application/xml", response.media_type
    actual = Nokogiri::XML(response.body).remove_namespaces!.xpath("//loc").map(&:text)
    expected = [
      root_path,
      pricing_path,
      lecture_slides_to_study_plan_path,
      exam_study_plan_maker_path,
      compare_gemini_notebook_path,
      compare_studyfetch_path,
      *SampleLesson.all.map { |lesson| sample_lesson_path(topic: lesson.fetch("slug")) }
    ].map { |path| "https://knowablestudy.com#{path}" }

    assert_equal expected.sort, actual.sort
    assert_not_includes actual, "https://knowablestudy.com/signup"
    assert_not_includes actual, "https://knowablestudy.com/pdf-summarizer"
    assert_not_includes actual, "https://knowablestudy.com/study-guide-maker"
    assert_not_includes actual, "https://knowablestudy.com#{share_path(shared_summary.share_token)}"
    assert_not_includes actual, "https://knowablestudy.com#{public_lesson_path(token: shared_lesson.share_token)}"
  end

  private
    def parse_json_ld
      script = css_select("script[type='application/ld+json']").first
      assert_not_nil script, "Expected a JSON-LD script tag"
      JSON.parse(script.text)
    end
end
