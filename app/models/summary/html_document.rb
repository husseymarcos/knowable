class Summary::HtmlDocument
  TAGS_SET = StudyDocument::TAGS.to_set.freeze
  ATTRIBUTES_SET = StudyDocument::ATTRIBUTES.to_set.freeze
  private_constant :TAGS_SET, :ATTRIBUTES_SET

  def initialize(content)
    @content = content
    raise StudyDocument::InvalidContent, "Study notes are too large. Try a narrower focus and generate again." if content.to_s.bytesize > StudyDocument::MAX_BYTES
  end

  def validate!
    @fragment = StudyDocument.validate_article!(
      @content,
      size_message: "Study notes are too large. Try a narrower focus and generate again.",
      invalid_message: "The model returned incomplete or unsupported study notes. Try generating again with a narrower focus."
    )
    self
  end

  def title = fragment.at_css("h1")&.text&.strip

  def content = { "html" => fragment.to_html }

  def html(reader: false, print: false)
    reading = fragment.dup
    reading.css("h1").remove
    if print
      reading.css("details").remove
      reading.css("section").each do |section|
        body = section.dup
        body.css("h2, h3, h4").remove
        section.remove if body.text.strip.empty?
      end
    end
    if reader
      anchors = sections.map(&:anchor)
      reading.css("h2").each_with_index do |heading, index|
        heading["id"] = anchors[index]
        heading["tabindex"] = "-1"
        heading["data-summary-reading-target"] = "heading"
      end
    end
    reading.to_html
  end

  def sections
    @sections ||= StudyDocument.sections(fragment, selector: "h2", anchor_prefix: "section-heading-", anchor_offset: 1)
  end

  def section_count
    @section_count ||= fragment.css("h2").size
  end

  def sources = fragment.css("footer li, footer p").map { |source| source.text.strip }.compact_blank
  def preview = @preview ||= fragment.at_css("p")&.text&.strip
  def reading_minutes = @reading_minutes ||= [ (fragment.text.split.size / 200.0).round, 1 ].max

  private
    def fragment
      @fragment ||= load_fragment(@content.to_s)
    end

    # Saved summaries persist HTML that already passed validate!. Re-sanitizing it
    # on every read repeats the parse, scrub and serialize passes. Reuse the plain
    # parse when the tree already stays inside the shared allowlist, and fall back
    # to the sanitizer for anything else (fresh model output, legacy or hostile HTML).
    def load_fragment(html)
      parsed = Nokogiri::HTML5.fragment(html, max_errors: 50)
      parsed.errors.empty? && permitted_tree?(parsed) ? parsed : StudyDocument.fragment(html)
    end

    def permitted_tree?(node)
      node.children.all? do |child|
        case child
        when Nokogiri::XML::Element
          TAGS_SET.include?(child.name) &&
            child.attribute_nodes.all? { |attribute| ATTRIBUTES_SET.include?(attribute.name) } &&
            permitted_tree?(child)
        when Nokogiri::XML::Text
          true
        else
          false
        end
      end
    end
end
