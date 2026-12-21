require "test_helper"

class SelfChecksTest < ActionDispatch::IntegrationTest
  test "owner and public readers include native self-checks while PDF omits them" do
    summary = summaries(:physics_summary)
    summary.update!(content: { "html" => "<article><h1>Motion</h1><h2>Force</h2><p>Force changes motion.</p><details open><summary>What changes motion?</summary><p>Force, according to lecture.pdf, page 2.</p></details><footer><p>lecture.pdf, page 2</p></footer></article>" })
    summary.share!
    sign_in_as users(:ada)

    [ summary_path(summary), share_path(summary.share_token) ].each do |path|
      get path
      assert_response :success
      assert_select ".study-notes details:not([open]) > summary", text: "What changes motion?"
      assert_select ".study-notes details > p", text: "Force, according to lecture.pdf, page 2."
      assert_select ".study-notes form, .study-notes input, .study-notes [data-action]", count: 0
    end

    pdf_html = PrintDocument.html(summary)
    notes = Nokogiri::HTML5(pdf_html).at_css(".study-notes")
    assert_empty notes.css("details, summary")
    assert_not_includes notes.text, "What changes motion?"
    assert_includes notes.text, "Force changes motion."
    assert_includes notes.text, "lecture.pdf, page 2"
  end
end
