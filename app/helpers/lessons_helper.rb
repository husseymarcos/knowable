module LessonsHelper
  def lesson_reader_html(document, lesson:, url_options: {}, anchor_prefix: "lesson-section-")
    references = lesson.citation_references
    document_kind = lesson_document_cache_kind(document, lesson)
    if document_kind && lesson.persisted? && lesson.current_revision&.persisted?
      cache_key = [
        "lesson-reader-html-v1",
        document_kind,
        lesson.cache_key_with_version,
        lesson.current_revision.cache_key_with_version,
        anchor_prefix,
        references.transform_values(&:id),
        url_options
      ]
      return Rails.cache.fetch(cache_key, expires_in: 7.days) do
        source_citations(document.reader_html(title: false, anchor_prefix:), references: references, url_options: url_options).to_str
      end.html_safe
    end

    source_citations(document.reader_html(title: false, anchor_prefix:), references: references, url_options: url_options)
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
