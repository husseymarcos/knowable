require "test_helper"

class CitationsHelperTest < ActionView::TestCase
  # The only text the helper may change is inside a citation link, which now carries a short
  # label. Everything around it has to survive byte for byte.
  test "links references and page ranges without changing the prose around them" do
    [ [ "antiqua_et_nova.pdf", [nil, 2, 3, nil] ], [ "antiqua_et_nova.txt", [nil, nil, nil, nil] ] ].each do |filename, pages|
      material = create_material(courses(:physics), filename: filename)
      html = "<p>Según #{filename}, A &amp; B (#{filename}, p. 2); #{filename}, pp. 3–5.</p><footer><p>#{filename}</p></footer><pre><code>#{filename}</code></pre><p>missing.pdf; other_#{filename}</p>"
      linked = Nokogiri::HTML5.fragment(source_citations(html, references: references_for(material)))

      # Only the citation labels changed. A bare filename in the body is still a citation, while the
      # code block and the filenames that do not belong to this course are left exactly as written.
      assert_equal "Según Antiqua et nova, A & B (Antiqua et nova, p. 2); Antiqua et nova, pp. 3–5.", linked.at_css("p").text
      assert_equal "Antiqua et nova", linked.at_css("footer").text
      assert_equal filename, linked.at_css("code").text
      assert_equal "missing.pdf; other_#{filename}", linked.css("p").last.text
      assert_equal pages.map { |page| material_url(material, page: page) }, linked.css("a").map { |link| link["href"] }
      assert linked.css("a").all? { |link| link["target"] == "_blank" && link["data-turbo"] == "false" }
      assert_empty linked.css("code a")
    end
  end

  # A stored filename breaks a sentence, so the citation shows a readable label and keeps the
  # page. The full name has to stay reachable, or the link points at nothing identifiable.
  test "citations show a concise label, keep the page reference and carry the full filename" do
    material = create_material(courses(:physics), filename: "Week03_cohesive_forces_lecture_slides.pdf")
    html = "<p>See Week03_cohesive_forces_lecture_slides.pdf, p. 4 and Week03_cohesive_forces_lecture_slides.pdf, pp. 12-15.</p>"
    links = Nokogiri::HTML5.fragment(source_citations(html, references: references_for(material))).css("a")

    assert_equal [ "Week03 cohesive forces…, p. 4", "Week03 cohesive forces…, pp. 12-15" ], links.map { |link| link.text }
    assert_equal [ "Week03_cohesive_forces_lecture_slides.pdf" ] * 2, links.map { |link| link["title"] }
    assert_equal [ material_url(material, page: 4), material_url(material, page: 12) ], links.map { |link| link["href"] }
  end

  test "a short filename needs no truncation and keeps its own capitalisation" do
    assert_equal "PPT3 cohesion", source_citation_label("PPT3_cohesion.pdf")
    assert_equal "PPT3 cohesion, p. 2", source_citation_label("PPT3_cohesion.pdf", ", p. 2")
  end

  test "repeated citations preserve page labels and use each render's references and host" do
    filename = "guía.pdf"
    first = create_material(courses(:physics), filename: filename)
    second = create_material(courses(:physics), filename: filename)
    html = "<p>#{filename}, p. 2 &amp; #{filename}, p. 2; #{filename}, pp. 2–4.</p><p>#{filename}, página 2</p>"

    [ [ first, "first.example.test" ], [ second, "second.example.test" ] ].each do |material, host|
      linked = Nokogiri::HTML5.fragment(source_citations(html, references: references_for(material), url_options: { host: host }))

      assert_equal [ "Guía, p. 2", "Guía, p. 2", "Guía, pp. 2–4", "Guía, página 2" ], linked.css("a").map(&:text)
      assert_equal [ material_url(material, host: host, page: 2) ] * 4, linked.css("a").map { |link| link["href"] }
      assert_equal "Guía, p. 2 & Guía, p. 2; Guía, pp. 2–4.", linked.at_css("p").text
    end
  end

  test "escapes filenames and text and does not nest existing links" do
    material = create_material(courses(:physics), filename: "A&B.pdf")
    html = '<p>A&amp;B.pdf &lt;script&gt;</p><a href="https://example.org">A&amp;B.pdf</a>'
    linked = Nokogiri::HTML5.fragment(source_citations(html, references: references_for(material)))

    # The new citation escapes its label; the author's own link keeps its text untouched.
    assert_equal [ "A&B", "A&B.pdf" ], linked.css("a").map(&:text)
    assert_includes linked.to_html, "&lt;script&gt;"
    assert_equal 2, linked.css("a").size
    assert_empty linked.css("script, a a")
  end

  test "citation candidates inside protected ancestors stay unchanged" do
    material = create_material(courses(:physics), filename: "guía.pdf")
    html = "<p>Ordinary <em>prose</em> &amp; context.</p>" \
      '<a href="https://example.org"><strong>guía.pdf, p. 2</strong></a>' \
      "<pre><span>guía.pdf, p. 3</span></pre><code><em>guía.pdf</em></code>" \
      "<p>Read <strong>guía.pdf, p. 4</strong> &amp; continue.</p>"

    linked = Nokogiri::HTML5.fragment(source_citations(html, references: references_for(material)))

    assert_equal "Ordinary prose & context.", linked.css("p").first.text
    assert_equal "Read Guía, p. 4 & continue.", linked.css("p").last.text
    assert_equal [ material_url(material, page: 4) ], linked.css("a.text-link").map { |link| link["href"] }
    assert_equal "guía.pdf, p. 2", linked.at_css('a[href="https://example.org"]').text
    assert_equal "guía.pdf, p. 3", linked.at_css("pre span").text
    assert_equal "guía.pdf", linked.at_css("code em").text
    assert_empty linked.css("a a, pre a, code a")
  end

  test "PDF rendering uses the configured app host for source links" do
    material = create_material(courses(:physics), filename: "notes.pdf", status: :ready)
    summary = summaries(:physics_summary)
    summary.update!(content: { "html" => "<article><h1>Notes</h1><h2>Motion</h2><p>notes.pdf, p. 2</p></article>" })

    html = PrintDocument.html(summary)
    link = Nokogiri::HTML5.parse(html).at_css(".study-notes a")

    assert_equal material_url(material, **Rails.application.config.action_mailer.default_url_options, page: 2), link["href"]
  end

  private
    def references_for(*materials)
      materials.index_by(&:filename)
    end
end
