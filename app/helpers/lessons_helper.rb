module LessonsHelper
  def lesson_reader_html(document, lesson:, url_options: {}, anchor_prefix: "lesson-section-")
    document_kind = lesson_document_cache_kind(document, lesson)
    if document_kind && lesson.persisted? && lesson.current_revision&.persisted?
      # Resolve only filename -> id for the key (one memoized ids query); the
      # full materials load runs solely on a cache miss, inside the block.
      cache_key = [
        "lesson-reader-html-v1",
        document_kind,
        lesson.cache_key_with_version,
        lesson.current_revision.cache_key_with_version,
        anchor_prefix,
        lesson.citation_reference_ids,
        url_options
      ]
      return Rails.cache.fetch(cache_key, expires_in: 7.days) do
        source_citations(document.reader_html(title: false, anchor_prefix:), references: lesson.citation_references, url_options: url_options).to_str
      end.html_safe
    end

    source_citations(document.reader_html(title: false, anchor_prefix:), references: lesson.citation_references, url_options: url_options)
  end

  # The lesson cut at its sections, so a problem can follow the part it checks.
  # section is nil for anything the lesson says before its first section.
  Part = Data.define(:section, :html) do
    def dom_id = section ? "lesson-part-#{section}" : "lesson-part-intro"
  end

  def lesson_reader_parts(lesson, url_options: {})
    article = Nokogiri::HTML5.fragment(lesson_reader_html(lesson.document, lesson: lesson, url_options: url_options)).at_css("article")
    parts, intro = [], +""
    article.children.each do |node|
      if node.name == "section"
        parts << Part.new(section: parts.size, html: node.to_html.html_safe)
      elsif parts.any?
        parts[-1] = parts.last.with(html: parts.last.html + node.to_html.html_safe)
      else
        intro << node.to_html
      end
    end
    intro.present? && intro.strip.present? ? [ Part.new(section: nil, html: intro.html_safe), *parts ] : parts
  end

  private
    def lesson_document_cache_kind(document, lesson)
      if lesson.current_revision && document.equal?(lesson.document)
        :body
      elsif lesson.reference_html.present? && document.equal?(lesson.reference_document)
        :reference
      end
    end
end
