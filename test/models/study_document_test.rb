require "test_helper"

class StudyDocumentTest < ActiveSupport::TestCase
  test "sections expose a lesson's heading, text, safe markup and anchor" do
    html = "<article><h1>Forces</h1><section><h2>Interactions</h2><p onclick=\"bad()\">Gravity.</p><script>bad()</script></section></article>"

    structure = StudyDocument.structure(html)
    section = structure.sections.first

    assert_equal "Interactions", section.heading
    assert_equal "Interactions Gravity.", section.text
    assert_equal "lesson-section-0", section.anchor
    assert_includes section.html, "Gravity."
    assert_not_includes section.html, "onclick"
    assert_equal "Forces Interactions", structure.headings
  end

  test "validate_article! enforces the shared article contract and byte limit" do
    valid = "<article><h1>Forces</h1><section><h2>Interactions</h2><p>Identify each force.</p></section></article>"
    assert_equal "Forces", StudyDocument.validate_article!(valid).at_css("h1").text

    [
      nil,
      "",
      '{"title":"JSON"}',
      "<h1>Forces</h1><h2>Interactions</h2><p>Body</p>",
      valid.delete_suffix("</article>"),
      valid + valid,
      valid.sub("<h1>Forces</h1>", ""),
      valid.gsub(/<h2>.*?<\/h2>/, ""),
      "<article><h1>Forces</h1><h2>Interactions</h2><p></p></article>",
      "<article><h1>Forces</h1><h2>Interactions</h2><p>Broken</div></article>",
      "x" * (StudyDocument::MAX_BYTES + 1)
    ].each do |html|
      assert_raises(StudyDocument::InvalidContent, html.inspect.first(100)) do
        StudyDocument.validate_article!(html)
      end
    end
  end

  test "validate_article! prunes removed elements with their children and preserves search_fields parity" do
    html = "<article><h1>Forces\u00A0&amp;\u00A0Motion</h1><section><h2>Interactions</h2><p>Gravity\u00A0pulls.</p><script>bad()</script><style>body{}</style><form><p>Hidden form</p></form><custom>Kept text</custom></section></article>"

    fragment = StudyDocument.validate_article!(html)
    rendered = fragment.to_html

    assert_not_includes rendered, "bad()"
    assert_not_includes rendered, "body{}"
    assert_not_includes rendered, "Hidden form"
    assert_includes rendered, "Kept text"
    assert_not_includes rendered, "<custom"

    headings, body = StudyDocument.search_fields(fragment)
    assert_equal "Forces & Motion Interactions", headings
    assert_equal "Forces & Motion Interactions Gravity pulls. Kept text", body
    assert_equal StudyDocument.headings(fragment), headings
    assert_equal StudyDocument.text(fragment), body
  end
end
