require "test_helper"

class Summary::SelfChecksTest < ActiveSupport::TestCase
  test "keeps native disclosures closed and strips model-authored behavior" do
    doc = Summary::HtmlDocument.new('<article><h1>Motion</h1><h2>Force</h2><p>Force changes motion.</p><details open name="quiz" class="evil" onclick="alert(1)"><summary tabindex="-1">What changes motion?</summary><p><strong>Force</strong>, according to lecture.pdf, page 2.</p></details></article>').validate!
    check = Nokogiri::HTML5.fragment(doc.html).at_css("details")

    assert check, "Self-check disclosure should survive sanitization"
    assert_empty check.attribute_nodes
    assert_equal "What changes motion?", check.at_css("summary").text
    assert_empty check.at_css("summary").attribute_nodes
    assert_equal "Force", check.at_css("p strong").text
    assert_includes doc.content.fetch("html"), "<details>"
  end

  test "print content omits every question and answer and preserves explanation and sources" do
    doc = Summary::HtmlDocument.new("<article><h1>Motion</h1><h2>Force</h2><p>Force changes motion.</p><details><summary>Question one?</summary><p>Answer one.</p></details><details><summary>Question two?</summary><p>Answer two.</p></details><footer><p>lecture.pdf, page 2</p></footer></article>")
    printed = Nokogiri::HTML5.fragment(doc.html(print: true))

    assert_empty printed.css("details, summary")
    assert_not_includes printed.text, "Question"
    assert_not_includes printed.text, "Answer"
    assert_includes printed.text, "Force changes motion."
    assert_includes printed.text, "lecture.pdf, page 2"
    assert_equal 2, Nokogiri::HTML5.fragment(doc.html).css("details").size
  end
end
