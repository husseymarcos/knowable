require "test_helper"

class SampleSummariesTest < ActionDispatch::IntegrationTest
  test "visitors can read the saved generated sample without an account" do
    assert_no_difference ["Summary.count", "Course.count"] do
      get sample_summary_path
    end
    assert_response :success
    assert_select "h1", text: SampleSummary.load.title, count: 1
    assert_select ".study-notes table", minimum: 1
    assert_select ".study-notes details", minimum: 1
    assert_select "a[href=?]", sample_summary_pdf_path
    assert_select "nav[aria-label='Study note sections'] a", minimum: 1
  end

  test "public PDF download is an attachment rather than an authenticated or live generation request" do
    get sample_summary_pdf_path
    assert_response :success
    assert_equal "application/pdf", response.media_type
    assert_match /attachment.*knowable-big-o-summary.pdf/, response.headers["Content-Disposition"]
    assert response.body.start_with?("%PDF-")
  end
end
