require "test_helper"

class Summary::HtmlDocumentTest < ActiveSupport::TestCase
  test "PDF omits empty self-check sections while retaining explanations" do
    doc = Summary::HtmlDocument.new("<article><h1>Notes</h1><section><h2>Explanation</h2><p>Keep this.</p></section><section><h2>Self-checks</h2><details><summary>Question?</summary><p>Answer.</p></details></section></article>")
    printed = Nokogiri::HTML5.fragment(doc.html(print: true))

    assert_equal ["Explanation"], printed.css("h2").map(&:text)
    assert_includes printed.text, "Keep this."
    assert_equal 1, Nokogiri::HTML5.fragment(doc.html).css("details").size
  end

  test "keeps semantic notes and derives reader metadata" do
    doc = Summary::HtmlDocument.new('<article><h1>Movimiento</h1><section><h2>Fuerza</h2><p>La fuerza cambia el movimiento.</p><table><tr><th scope="col">Unidad</th><td>N</td></tr></table><p>E = mc<sup>2</sup></p></section><footer><p>notes.pdf, página 2</p></footer></article>')

    doc.validate!
    assert_equal "Movimiento", doc.title
    assert_equal ["Fuerza"], doc.sections.map(&:heading)
    assert_equal "La fuerza cambia el movimiento.", doc.preview
    assert_equal ["notes.pdf, página 2"], doc.sources
    assert_equal 1, doc.reading_minutes
    assert_not_includes doc.html, "<h1>"
    assert_includes doc.html, '<th scope="col">'
    assert_includes doc.html, "<sup>2</sup>"
  end

  test "removes executable markup assets and attributes even from stored content" do
    doc = Summary::HtmlDocument.new('<article><h1>Notes</h1><h2 id="app" class="summary-toolbar" style="position:fixed" onclick="alert(1)">Motion</h2><p>Safe</p><script>alert(1)</script><style>body{display:none}</style><iframe src="https://evil.test"></iframe><img src="https://evil.test"><svg><script>alert(1)</script></svg><a href="javascript:alert(1)">Link</a><form action="/logout"><button>Submit</button></form><div data-controller="dialog">Text</div></article>')

    fragment = Nokogiri::HTML5.fragment(doc.html)
    assert_empty fragment.css("script, style, iframe, img, svg, a, form, button")
    assert_empty fragment.css("[id], [class], [style], [onclick], [href], [src], [data-controller]")
    assert_includes fragment.text, "Safe"
  end

  test "reader anchors are stable app-owned IDs even for duplicate hostile headings" do
    doc = Summary::HtmlDocument.new('<article><h1>Notes</h1><h2 id="evil" data-controller="dialog">Motion</h2><p>Text</p><h2>Motion</h2><p>More text</p></article>')
    headings = Nokogiri::HTML5.fragment(doc.html(reader: true)).css("h2")

    assert_equal ["section-heading-1", "section-heading-2"], headings.map { |heading| heading["id"] }
    assert headings.all? { |heading| heading["tabindex"] == "-1" && heading["data-summary-reading-target"] == "heading" }
    assert_not_includes doc.content.fetch("html"), "section-heading"
    assert_empty Nokogiri::HTML5.fragment(doc.html).css("[id], [tabindex], [data-summary-reading-target]")
  end

  test "reuses already-sanitized persisted HTML without changing it" do
    source = '<article><h1>Notes</h1><section><h2>Motion</h2><p>Force <strong>changes</strong> motion.</p><table><tr><th scope="col">Unit</th><td>N</td></tr></table></section></article>'
    stored = Summary::HtmlDocument.new(source).validate!.content.fetch("html")
    reread = Summary::HtmlDocument.new(stored)

    StudyDocument.stub(:fragment, ->(*) { raise "persisted HTML should not be re-sanitized" }) do
      assert_equal stored, reread.content.fetch("html")
      assert_equal "Notes", reread.title
      assert_equal ["Motion"], reread.sections.map(&:heading)
    end
  end

  test "still sanitizes disallowed markup that is not a removed element" do
    doc = Summary::HtmlDocument.new("<article><h1>Notes</h1><h2>Motion</h2><p>Keep <marquee>this text</marquee>.</p><!-- hidden --></article>")
    fragment = Nokogiri::HTML5.fragment(doc.html)

    assert_empty fragment.css("marquee")
    assert_includes fragment.text, "Keep this text"
    assert_not_includes doc.html, "hidden"
  end
end
