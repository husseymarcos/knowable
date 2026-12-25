require "test_helper"

class Lesson::HtmlDocumentTest < ActiveSupport::TestCase
  setup do
    @html = "<article><h1>Forces</h1><section><h2>Interactions</h2><p>Identify each force.</p></section><section><h2>Check</h2><p>Draw the diagram.</p></section></article>"
    @document = Lesson::HtmlDocument.new(@html)
  end

  test "revisions sanitize the selected section and preserve the remaining document" do
    replacement = '<section><h2>Interactions</h2><p onclick="bad()">Contact and gravity. <a href="https://example.com/notes">Source</a></p><script>bad()</script></section>'
    revised = @document.revise_section(0, replacement)
    assert_equal "Forces", revised.title
    assert_equal @document.section_html(1), revised.section_html(1)
    assert_includes revised.section_html(0), "Contact and gravity."
    assert_includes revised.section_html(0), 'href="https://example.com/notes"'
    assert_empty Nokogiri::HTML5.fragment(revised.html).css("script, [onclick]")
    assert_equal @html, @document.html
    assert_equal [ "Interactions", "Check" ], @document.sections.map(&:heading)
    assert_equal [ "Interactions Identify each force.", "Check Draw the diagram." ], @document.sections.map(&:text)
    assert_equal [ "lesson-section-0", "lesson-section-1" ], @document.sections.map(&:anchor)
  end

  test "revisions reject invalid sections without changing the document" do
    [nil, "", "<section><h2>Other topic</h2><p>Changed.</p></section>",
      "<section><h2>Interactions</h2><p>Changed.</p></section><p>Extra</p>",
      "<section><h2>Interactions</h2><p>Broken</div></section>",
      "x" * (StudyDocument::MAX_BYTES + 1)].each do |replacement|
      assert_raises(StudyDocument::InvalidContent) { @document.revise_section(0, replacement) }
      assert_equal @html, @document.html
    end
    [-1, 2, nil, "0"].each do |index|
      assert_raises(StudyDocument::InvalidContent) { @document.section_html(index) }
      assert_raises(StudyDocument::InvalidContent) { @document.revise_section(index, @document.section_html(0)) }
    end
  end

  test "lesson validation rejects incomplete or unsupported documents" do
    [nil, "", @html.delete_suffix("</article>"), @html + @html,
      @html.sub("<h1>Forces</h1>", ""), @html.gsub(/<h2>.*?<\/h2>/, ""),
      "<article><h1>Forces</h1><h2>Interactions</h2><p></p></article>",
      "x" * (StudyDocument::MAX_BYTES + 1)].each do |html|
      assert_raises(StudyDocument::InvalidContent) { Lesson::HtmlDocument.new(html) }
    end
  end

  test "safe links survive while executable links and reader attributes are removed" do
    html = '<article><h1>Forces</h1><section id="app" data-controller="dialog" class="lesson-example evil-class"><h2>Interactions</h2><aside class="lesson-callout lesson-callout--insight injected"><p><a href="javascript:alert(1)">Bad</a><a href="https://user:pass@example.com">Credentials</a><a href="#reference">Reference</a><a href="https://example.com/notes">Source</a></p></aside><p class="unknown-only">Plain</p></section></article>'
    document = Lesson::HtmlDocument.new(html)
    fragment = Nokogiri::HTML5.fragment(document.html)
    assert_equal ["#reference", "https://example.com/notes"], fragment.css("a[href]").map { |link| link["href"] }
    assert_empty fragment.css("[id], [data-controller]")
    assert_equal "lesson-example", fragment.at_css("section")["class"]
    assert_equal "lesson-callout lesson-callout--insight", fragment.at_css("aside")["class"]
    assert_nil fragment.at_css("p:last-of-type")["class"]
    reading = Nokogiri::HTML5.fragment(document.reader_html(title: false))
    assert_empty reading.css("h1")
    assert_equal "lesson-section-0", reading.at_css("section")["id"]
    assert_equal "Forces", document.title
  end

  test "valid widgets keep their data attributes and are marked for hydration" do
    html = <<~HTML
      <article><h1>Understanding machines</h1>
        <section><h2>What a test sees</h2><p>Behavior is observable.</p>
          <div data-widget="key" data-correct-label="Correct">
            <p data-widget-label>Key idea</p>
            <p data-key>It can see what a system <button type="button" data-mask>does</button>.</p>
            <p data-after>That is performance.</p>
          </div>
        </section>
        <section><h2>Sort the claims</h2><p>Sort each claim.</p>
          <div data-widget="sort" data-correct-label="Correct" data-incorrect-label="Not quite">
            <p data-widget-label>Sort it</p>
            <div data-pool><button type="button" data-item="a">Gives an answer</button></div>
            <div data-buckets><div data-bucket="a" role="button" tabindex="0"><strong>Can show</strong><div data-bucket-items></div></div></div>
            <p data-feedback></p>
          </div>
        </section>
      </article>
    HTML

    fragment = Nokogiri::HTML5.fragment(Lesson::HtmlDocument.new(html).html)
    widgets = fragment.css("[data-widget]")

    assert_equal %w[key sort], widgets.map { |widget| widget["data-widget"] }
    assert_equal %w[lesson-widget lesson-widget], widgets.map { |widget| widget["data-controller"] }
    assert_equal "a", fragment.at_css("[data-item]")["data-item"]
    assert_equal "button", fragment.at_css("[data-mask]").name
    assert_equal "button", fragment.at_css("[data-mask]")["type"]
    assert_empty fragment.css("script, style, [onclick]")
  end

  test "unknown or incomplete widgets are stripped without losing the lesson" do
    html = <<~HTML
      <article><h1>Understanding machines</h1>
        <section><h2>What a test sees</h2><p>Behavior is observable.</p>
          <div data-widget="carousel"><p>Not a real widget.</p></div>
          <div data-widget="sort"><p data-widget-label>Sort it</p><div data-pool><button type="button" data-item="missing">No bucket</button></div></div>
          <div data-widget="judge"><div data-deck><div data-card data-answer="maybe">Bad answer</div></div></div>
          <div data-widget="predict"><div data-options><button type="button" data-option data-correct="true">One</button></div></div>
        </section>
      </article>
    HTML

    document = Lesson::HtmlDocument.new(html)
    fragment = Nokogiri::HTML5.fragment(document.reader_html)

    assert_empty fragment.css("[data-widget]")
    assert_includes document.html, "Not a real widget."
    assert_empty fragment.css("script")
  end

  test "read_persisted falls back to full validation when disallowed markup or unvalidated widgets appear" do
    hostile = '<article><h1>Forces</h1><section><h2>Interactions</h2><p onclick="bad()">Safe</p><div data-widget="carousel"><p>Keep</p></div></section></article>'
    fragment = Nokogiri::HTML5.fragment(Lesson::HtmlDocument.read_persisted(hostile).html)

    assert_empty fragment.css("[onclick], [data-widget]")
    assert_includes fragment.text, "Safe"
    assert_includes fragment.text, "Keep"
  end
end
