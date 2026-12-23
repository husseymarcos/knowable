class Lesson::HtmlDocument
  TAGS = (StudyDocument::TAGS + %w[a button]).freeze
  TAGS_SET = TAGS.to_set.freeze
  ATTRIBUTES = (StudyDocument::ATTRIBUTES + %w[href class] + Lesson::Widgets::ATTRIBUTES).freeze
  ATTRIBUTES_SET = ATTRIBUTES.to_set.freeze
  ALLOWED_CLASSES = %w[
    lesson-callout
    lesson-callout--insight
    lesson-callout--trap
    lesson-callout--jargon
    lesson-formula
    lesson-example
    lesson-steps
    lesson-check
    lesson-diagram
  ].to_set.freeze

  # A term the lesson explains in plain words, and the section that explains it.
  Idea = Data.define(:term, :meaning, :section)
  IDEA_TERM_LENGTH = 3..60

  # Saved lessons persist HTML that already passed validate_article!. Reuse the
  # plain parse when the tree stays inside the lesson allowlist, and fall back
  # to full validation + scrubbing for anything else.
  def self.read_persisted(html)
    source = html.to_s
    if source.bytesize <= StudyDocument::MAX_BYTES
      parsed = Nokogiri::HTML5.fragment(source, max_errors: 50)
      if parsed.errors.empty? && permitted_tree?(parsed)
        doc = allocate
        doc.instance_variable_set(:@fragment, parsed)
        return doc
      end
    end

    new(html)
  end

  def self.safe_href?(href)
    uri = URI.parse(href) rescue nil
    uri && ((%w[http https].include?(uri.scheme) && uri.host.present? && uri.userinfo.nil?) || href.match?(/\A#[a-zA-Z0-9_-]+\z/))
  end

  def self.permitted_tree?(node)
    node.children.all? do |child|
      case child
      when Nokogiri::XML::Element
        TAGS_SET.include?(child.name) &&
          permitted_attributes?(child) &&
          permitted_tree?(child)
      when Nokogiri::XML::Text
        true
      else
        false
      end
    end
  end
  private_class_method :permitted_tree?

  def self.permitted_attributes?(element)
    has_widget = element.key?("data-widget")
    return false if has_widget && element["data-controller"] != "lesson-widget"

    element.attribute_nodes.all? do |attribute|
      name = attribute.name
      if name == "class"
        attribute.value.to_s.split.all? { |token| ALLOWED_CLASSES.include?(token) }
      elsif name == "href"
        element.name == "a" && safe_href?(attribute.value.to_s)
      elsif name == "data-controller"
        has_widget && attribute.value == "lesson-widget"
      else
        ATTRIBUTES_SET.include?(name)
      end
    end
  end
  private_class_method :permitted_attributes?

  def initialize(html)
    @fragment = StudyDocument.validate_article!(
      html,
      tags: TAGS,
      attributes: ATTRIBUTES,
      size_message: "The lesson is missing or too large.",
      invalid_message: "Nova returned an incomplete lesson."
    ) do |sanitized|
      filter_classes(sanitized) if html.match?(/class\s*=/i)
      filter_links(sanitized) if html.match?(/<a\b/i)
      Lesson::Widgets.filter(sanitized) if html.match?(/data-widget/i)
    end
  end

  def html = fragment.to_html
  def title = fragment.at_css("h1")&.text&.strip
  def search_fields = StudyDocument.search_fields(fragment)

  # One section as a value: heading, text, safe markup and reader anchor.
  def sections
    @sections ||= StudyDocument.sections(fragment)
  end

  # The plain-words definitions: each one opens with its term in <strong>.
  def ideas
    @ideas ||= fragment.css("article > section").each_with_index.flat_map do |section, index|
      section.css(".lesson-callout--jargon").css("p, li").filter_map { |node| idea_from(node, index) }
    end
  end

  def section_html(index)
    section_at(fragment, index).to_html
  end

  def revise_section(index, html)
    revised = fragment.dup
    section = section_at(revised, index)
    StudyDocument.check_size!(html, message: "Nova returned an invalid section.")

    replacement = Nokogiri::HTML5.fragment(html, max_errors: 50)
    children = replacement.children.reject { |node| node.text? && node.text.strip.empty? }
    unless replacement.errors.empty? && children.size == 1 && children.first.name == "section" && children.first.at_css("h2")&.text == section.at_css("h2")&.text
      raise StudyDocument::InvalidContent, "Nova returned an invalid section."
    end

    section.replace(replacement)
    self.class.new(revised.to_html)
  end

  def reader_html(title: true, anchor_prefix: "lesson-section-")
    reading = fragment.dup
    reading.css("h1").remove unless title
    reading.css("article > section").each_with_index { |section, index| section["id"] = "#{anchor_prefix}#{index}" }
    reading.to_html.html_safe
  end

  private
    attr_reader :fragment

    def idea_from(node, section)
      strong = node.element_children.first
      return unless strong&.name == "strong" && node.text.strip.start_with?(strong.text.strip)

      term = strong.text.squish.sub(/[\s:.,;–—-]+\z/, "")
      meaning = node.text.strip.delete_prefix(strong.text.strip).squish.sub(/\A[\s:.,;–—-]+/, "")
      Idea.new(term: term, meaning: meaning.upcase_first, section: section) if IDEA_TERM_LENGTH.cover?(term.length) && meaning.present?
    end

    def filter_classes(doc)
      doc.css("[class]").each do |node|
        kept = node["class"].to_s.split.select { |name| ALLOWED_CLASSES.include?(name) }
        if kept.any?
          node["class"] = kept.join(" ")
        else
          node.remove_attribute("class")
        end
      end
    end

    def filter_links(doc)
      doc.css("a").each do |link|
        href = link["href"].to_s
        link.remove_attribute("href") unless self.class.safe_href?(href)
      end
    end

    def section_at(document, index)
      section = document.css("article > section")[index] if index.is_a?(Integer) && index >= 0
      section || raise(StudyDocument::InvalidContent, "Choose a section from this lesson.")
    end
end
