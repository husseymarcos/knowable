module CitationsHelper
  # Link the filenames a document's prose cites, using the references fixed when the
  # document was generated. Unknown or ambiguous filenames stay readable text.
  # Resolution, cache keys, and the HTML rewriting live in SourceCitations;
  # this adapter only supplies the URL building (page anchors on PDFs).
  def source_citations(html, references:, url_options: {})
    SourceCitations.link_html(html, references:) do |material, page:|
      material_url(material, **url_options, page: (page if material.pdf?))
    end.html_safe
  end

  def source_citation_label(filename, page_text = nil)
    SourceCitations.label_for(filename, page_text)
  end
end
