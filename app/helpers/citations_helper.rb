module CitationsHelper
  # How many words of a filename survive into the prose. Past this the label stops being scannable
  # and the full name belongs in the link's title and at the destination.
  SOURCE_LABEL_WORDS = 3
  SOURCE_LABEL_MAX = 24

  # Link the filenames a document's prose cites, using the references fixed when the
  # document was generated. Unknown or ambiguous filenames stay readable text.
  def source_citations(html, references:, url_options: {})
    return html.html_safe if references.empty?

    filenames = Regexp.union(references.keys.sort_by { |name| -name.length })
    # ponytail: citations within one text node; use structured source IDs if generation changes format.
    citation = /(?<![\p{L}\p{N}_.\/-])(?<filename>#{filenames})(?![\p{L}\p{N}_-])(?<page_text>,\s*(?i:pp?\.|páginas?|pages?)\s*(?<page>[1-9]\d*)(?:\s*[-–]\s*[1-9]\d*)?)?/
    # A source often appears repeatedly. Reuse its link only within this render,
    # where references and URL options are fixed; preserve the exact page label.
    links = {}
    fragment = Nokogiri::HTML5.fragment(html)
    fragment.xpath(".//text()").each do |node|
      # Most prose has no citation. Only inspect ancestors and build replacement
      # pieces for text that can actually contain a source link.
      text = node.text
      next unless citation.match?(text)
      next if node.ancestors.any? { |parent| %w[a pre code].include?(parent.name) }

      # Match the original text, escaping only the pieces we put back into the document.
      offset = 0
      pieces = []
      text.to_enum(:scan, citation).each do
        match = Regexp.last_match
        material = references[match[:filename]]
        next unless material

        pieces << ERB::Util.html_escape(text[offset...match.begin(0)])
        pieces << (links[match[0]] ||= begin
          url = material_url(material, **url_options, page: (match[:page] if material.pdf?))
          link_to(source_citation_label(match[:filename], match[:page_text]), url, class: "text-link", title: match[:filename], target: "_blank", rel: "noopener", data: { turbo: false })
        end)
        offset = match.end(0)
      end
      next if pieces.empty?

      pieces << ERB::Util.html_escape(text[offset..])
      node.replace(pieces.join)
    end
    fragment.to_html.html_safe
  end

  # A stored filename interrupts a sentence, so the citation shows a short readable label and
  # keeps the page reference. The full filename stays on the link's title and at the destination.
  def source_citation_label(filename, page_text = nil)
    words = File.basename(filename, File.extname(filename)).tr("_-", "  ").split
    return "Source#{page_text}" if words.empty?

    label = words.first(SOURCE_LABEL_WORDS).join(" ").sub(/\A\p{Ll}/) { |char| char.upcase }
    label = "#{label[0, SOURCE_LABEL_MAX].rstrip}…" if label.length > SOURCE_LABEL_MAX || words.size > SOURCE_LABEL_WORDS
    "#{label}#{page_text}"
  end
end
