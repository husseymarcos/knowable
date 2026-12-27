require "test_helper"

class SummariesHelperTest < ActionView::TestCase
  test "formats emphasis and code while escaping untrusted HTML" do
    assert_equal "<strong>JWT</strong> uses <code>&lt;token&gt;</code> &lt;script&gt;alert(1)&lt;/script&gt;", summary_inline("**JWT** uses `<token>` <script>alert(1)</script>")
  end

  test "returns plain ASCII text unchanged without sanitizing" do
    result = summary_inline("Momentum is conserved (p = 0).")

    assert_equal "Momentum is conserved (p = 0).", result
    assert result.html_safe?
  end

  test "passes non-ASCII text through the formatting path unchanged" do
    assert_equal "Δp = 0 — café 🚀", summary_inline("Δp = 0 — café 🚀")
  end

  test "still sanitizes HTML-safe input instead of trusting it" do
    result = summary_inline("<script>alert(1)</script>Lesson".html_safe)

    assert_not_includes result, "<script>"
  end

  test "highlights code with the tagged language and escapes hostile source" do
    html = summary_code(Summary::Document::Block.new({
      "kind" => "code",
      "language" => "java",
      "body" => [ "public class App {", "<script>alert(1)</script>" ]
    }))

    code = Nokogiri::HTML5.fragment(html)
    assert_equal ["public", "class"], code.css("span.kd").map(&:text)
    assert_equal "App", code.at_css("span.nc").text
    assert_equal "public class App {\n<script>alert(1)</script>", code.text
    assert_empty code.css("script")
  end

  test "renders untagged code as escaped plain text when the guess misses" do
    html = summary_code(Summary::Document::Block.new({
      "kind" => "code",
      "body" => [ "<script>alert(1)</script>" ]
    }))

    assert_not_includes html, "<span"
    assert_includes html, "&lt;script&gt;"
  end
end
