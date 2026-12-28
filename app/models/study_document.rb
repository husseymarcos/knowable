# What a validated study document (a lesson, summary, or study map) has in common:
# the size cap, allowed markup, article contract, sanitizer, and sections readers ask for.
module StudyDocument
  MAX_BYTES = 250_000
  TAGS = %w[article section header footer h1 h2 h3 h4 p strong em b i u mark var kbd abbr ul ol li dl dt dd blockquote pre code table caption thead tbody tfoot tr th td figure figcaption aside div span br hr sup sub details summary].freeze
  ATTRIBUTES = %w[scope colspan rowspan].freeze
  REMOVED_ELEMENTS = "script, style, iframe, object, embed, svg, math, template, form, input, textarea, select, img, video, audio, source, link, meta, base".freeze
  REMOVED_ELEMENT_NAMES = REMOVED_ELEMENTS.split(", ").to_set.freeze

  class InvalidContent < StandardError; end

  class Scrubber < Rails::HTML::PermitScrubber
    def initialize(tags:, attributes:)
      super(prune: false)
      self.tags = tags.to_set
      self.attributes = attributes.to_set
      @allow_style = @attributes.include?("style")
    end

    def scrub(node)
      return CONTINUE if node.text?

      if node.element? && REMOVED_ELEMENT_NAMES.include?(node.name)
        node.remove
        return STOP
      end

      super
    end

    protected
      def scrub_css_attribute(node)
        super if @allow_style
      end
  end

  @scrubbers = {}
  @scrubbers_mutex = Mutex.new

  # One section of a document: its heading, readable text, safe markup and the
  # anchor its reader links to.
  Section = Data.define(:heading, :text, :html, :anchor)

  # Everything a search or a prompt needs from a document, without rendering it.
  # Reading does not validate, so partial or legacy revisions stay searchable.
  Structure = Data.define(:sections, :headings, :text)

  def self.check_size!(html, message: "The document is missing or too large.")
    return if html.is_a?(String) && html.bytesize <= MAX_BYTES

    raise InvalidContent, message
  end

  def self.validate_article!(html, tags: TAGS, attributes: ATTRIBUTES, size_message: "The document is missing or too large.", invalid_message: "The document is incomplete or unsupported.")
    check_size!(html, message: size_message)

    parsed = Nokogiri::HTML5.fragment(html, max_errors: 50)
    unless complete_article?(html, parsed)
      raise InvalidContent, invalid_message
    end

    scrub!(parsed, tags: tags, attributes: attributes)
    yield parsed if block_given?

    unless has_article_content?(parsed)
      raise InvalidContent, invalid_message
    end

    parsed
  end

  def self.fragment(html, tags: TAGS, attributes: ATTRIBUTES)
    scrub!(Nokogiri::HTML5.fragment(html.to_s, max_errors: 50), tags: tags, attributes: attributes)
  end

  # A lesson wraps each heading in <section>; a summary treats each h2 as a section.
  def self.sections(fragment, selector: "article > section", anchor_prefix: "lesson-section-", anchor_offset: 0)
    fragment.css(selector).each_with_index.map do |node, index|
      heading = node.name == "h2" ? node : node.at_css("h2")
      Section.new(heading: heading&.text&.strip.to_s, text: text(node), html: node.to_html, anchor: "#{anchor_prefix}#{index + anchor_offset}")
    end
  end

  def self.text(node)
    parts = []
    collect_node_text(node, parts)
    squish_text(parts.join(" "))
  end

  def self.headings(fragment) = fragment.css("h1, h2, h3").map { |node| text(node) }.join(" ")

  def self.search_fields(fragment)
    text_parts = []
    heading_parts = []
    collect_search_text(fragment, text_parts, heading_parts)
    [ heading_parts.join(" "), squish_text(text_parts.join(" ")) ]
  end

  def self.structure(html) = read(fragment(html))

  # Fast-path read of persisted HTML that already passed validation:
  # parse and verify the whole tree stays inside the allowlist, without
  # scrubbing. Returns the fragment, or nil when anything falls outside
  # (oversized, parse errors, a disallowed element or attribute) so the
  # caller falls back to full validation/scrubbing. The optional block
  # decides per element whether its attributes are permitted; without
  # one, only the given attributes may appear.
  def self.parse_persisted(html, tags: TAGS, attributes: ATTRIBUTES, &attribute_check)
    source = html.to_s
    return unless source.bytesize <= MAX_BYTES

    parsed = Nokogiri::HTML5.fragment(source, max_errors: 50)
    return unless parsed.errors.empty?

    tags_set = tags.is_a?(Set) ? tags : tags.to_set
    attributes_set = attributes.is_a?(Set) ? attributes : attributes.to_set
    return unless permitted_tree?(parsed, tags_set, attributes_set, &attribute_check)

    parsed
  end

  # Removes every element outside the allowlist (with its subtree) and
  # every attribute outside it, in place. For documents whose allowlist
  # includes elements the shared scrubber always removes (the study
  # map's svg/style), which therefore cannot use fragment().
  def self.strip_disallowed(fragment, tags:, attributes:)
    tags_set = tags.is_a?(Set) ? tags : tags.to_set
    attributes_set = attributes.is_a?(Set) ? attributes : attributes.to_set
    fragment.css("*").each do |node|
      if tags_set.include?(node.name)
        node.attribute_nodes.each { |attribute| node.remove_attribute(attribute.name) unless attributes_set.include?(attribute.name) }
      else
        node.remove
      end
    end
    fragment
  end

  def self.permitted_tree?(node, tags_set, attributes_set, &attribute_check)
    node.children.all? do |child|
      case child
      when Nokogiri::XML::Element
        tags_set.include?(child.name) &&
          permitted_attributes?(child, attributes_set, &attribute_check) &&
          permitted_tree?(child, tags_set, attributes_set, &attribute_check)
      when Nokogiri::XML::Text
        true
      else
        false
      end
    end
  end
  private_class_method :permitted_tree?

  def self.permitted_attributes?(element, attributes_set, &attribute_check)
    return attribute_check.call(element) if attribute_check

    element.attribute_nodes.all? { |attribute| attributes_set.include?(attribute.name) }
  end
  private_class_method :permitted_attributes?

  # Read already-sanitized persisted HTML without running the sanitizer again.
  def self.read_persisted(html) = read(Nokogiri::HTML5.fragment(html.to_s))

  def self.read(fragment)
    Structure.new(sections: sections(fragment), headings: headings(fragment), text: text(fragment))
  end

  def self.scrubber_for(tags, attributes)
    key = [ tags, attributes ]
    @scrubbers[key] || @scrubbers_mutex.synchronize do
      @scrubbers[key] ||= Scrubber.new(tags: tags, attributes: attributes)
    end
  end
  private_class_method :scrubber_for

  def self.scrub!(fragment, tags: TAGS, attributes: ATTRIBUTES)
    scrubber = scrubber_for(tags, attributes)
    fragment.children.to_a.each { |child| scrubber.traverse(child) }
    fragment
  end
  private_class_method :scrub!

  def self.collect_node_text(node, parts)
    child = node.child
    while child
      if child.text?
        parts << child.text
      elsif child.element? && child.child
        collect_node_text(child, parts)
      end
      child = child.next_sibling
    end
  end
  private_class_method :collect_node_text

  def self.collect_search_text(node, text_parts, heading_parts)
    child = node.child
    while child
      if child.text?
        text_parts << child.text
      elsif child.element?
        name = child.name
        if name == "h1" || name == "h2" || name == "h3"
          heading_text_parts = []
          collect_node_text(child, heading_text_parts)
          heading_parts << squish_text(heading_text_parts.join(" "))
          text_parts.concat(heading_text_parts)
        elsif child.child
          collect_search_text(child, text_parts, heading_parts)
        end
      end
      child = child.next_sibling
    end
  end
  private_class_method :collect_search_text

  UNICODE_SPACE_PATTERN = /[\u00A0\u1680\u2000-\u200A\u2028\u2029\u202F\u205F\u3000\uFEFF]/
  private_constant :UNICODE_SPACE_PATTERN

  def self.squish_text(str)
    str.ascii_only? || !str.match?(UNICODE_SPACE_PATTERN) ? str.split.join(" ") : str.squish
  end
  private_class_method :squish_text

  def self.complete_article?(html, parsed)
    html.strip.end_with?("</article>") &&
      parsed.errors.empty? &&
      parsed.children.reject { |node| node.text? && node.text.strip.empty? }.size == 1 &&
      parsed.at_css("article")&.parent == parsed
  end
  private_class_method :complete_article?

  def self.has_article_content?(sanitized)
    sanitized.css("h1").size == 1 &&
      sanitized.at_css("h1")&.text&.strip.present? &&
      sanitized.at_css("h2")&.text.present? &&
      sanitized.at_css("p, li, td, dd")&.text.present?
  end
  private_class_method :has_article_content?
end
