require "test_helper"

class SharesControllerTest < ActionDispatch::IntegrationTest
  test "anyone can read a shared ready summary" do
    summary = summaries(:physics_summary)
    summary.share!

    get share_path(summary.share_token)

    assert_response :success
    assert_includes response.body, "Motion"
    assert_select "body[data-design=document]"
    assert_select ".app-sidebar, .app-mobile-header, .site-footer, .summary-nav, .summary-hero, .summary-start", count: 0
    assert_select ".summary-masthead h1", text: summary.title
    assert_select ".summary-content p", minimum: 1
  end

  test "owner and public reader present identical sanitized HTML notes" do
    summary = summaries(:physics_summary)
    summary.update!(content: { "html" => '<article><h1>Motion</h1><h2 class="summary-toolbar" onclick="alert(1)">Force</h2><p>Accurate notes.</p><img src="https://evil.test"><script>alert(1)</script><footer><p>lecture.pdf, page 2</p></footer></article>' })
    summary.share!
    sign_in_as users(:ada)

    get summary_path(summary)
    assert_response :success
    owner_notes = Nokogiri::HTML5(response.body).at_css(".study-notes").to_html
    assert_select ".summary-actions"

    get share_path(summary.share_token)
    assert_response :success
    assert_equal owner_notes, Nokogiri::HTML5(response.body).at_css(".study-notes").to_html
    assert_select ".study-notes script, .study-notes img, .study-notes [onclick], .study-notes [class]", count: 0
    assert_select ".study-notes footer", text: "lecture.pdf, page 2"
  end

  test "both readers expose heading links and accessible reading progress" do
    summary = summaries(:physics_summary)
    summary.update!(content: { "html" => "<article><h1>Motion</h1><h2>First &amp; second</h2><p>Text</p><h2>First &amp; second</h2><p>More text</p></article>" })
    summary.share!
    sign_in_as users(:ada)

    [summary_path(summary), share_path(summary.share_token)].each do |path|
      get path
      assert_response :success
      assert_select "[data-controller~=summary-reading]"
      assert_select 'nav[aria-label="Study note sections"] a[href="#section-heading-1"]', text: "First & second"
      assert_select 'nav a[href="#section-heading-2"]', text: "First & second"
      assert_select 'h2#section-heading-1[tabindex="-1"]'
      assert_select 'h2#section-heading-2[tabindex="-1"]'
      assert_select 'progress[aria-label="Reading progress"][max="100"]'
    end

    pdf_html = PrintDocument.html(summary)
    assert_empty Nokogiri::HTML5(pdf_html).css("nav, progress, .summary-reading-controls, [data-summary-reading-target]")
  end

  test "unshared summary is not found" do
    get share_path(summaries(:physics_summary).share_token)

    assert_response :not_found
  end

  test "unfinished shared summary is not found" do
    summary = summaries(:failed_physics_summary)
    summary.update_columns(shared_at: Time.current)

    get share_path(summary.share_token)

    assert_response :not_found
  end
end
