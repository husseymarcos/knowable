class LearningPath::HtmlDocument
  PALETTE = { background: "#f4f4f5", ink: "#09090b", muted: "#71717a", accent: "#c9f431", blue: "#eaf4ff", line: "#e4e4e7", white: "#ffffff" }.freeze
  TAGS = (StudyDocument::TAGS + %w[style svg g path rect circle ellipse line polyline polygon text tspan defs marker linearGradient radialGradient stop title desc]).freeze
  ATTRIBUTES = (StudyDocument::ATTRIBUTES + %w[class id style role aria-label aria-labelledby aria-describedby aria-hidden data-session-position xmlns viewBox preserveAspectRatio width height x y x1 x2 y1 y2 cx cy r rx ry d points fill fill-opacity stroke stroke-width stroke-opacity stroke-linecap stroke-linejoin stroke-dasharray transform text-anchor dominant-baseline font-size font-family font-weight dx dy marker-end marker-start markerWidth markerHeight refX refY orient offset stop-color stop-opacity gradientUnits gradientTransform]).freeze
  attr_reader :fragment

  def initialize(html, positions:)
    StudyDocument.check_size!(html, message: "The study map is missing or too large.")
    @fragment = Nokogiri::HTML5.fragment(html)
    fragment.css("*").each do |node|
      if TAGS.include?(node.name)
        node.attribute_nodes.each { |attribute| node.remove_attribute(attribute.name) unless ATTRIBUTES.include?(attribute.name) }
      else
        node.remove
      end
    end
    actual = fragment.css("[data-session-position]").map { |node| Integer(node["data-session-position"], exception: false) }
    unless fragment.element_children.size == 1 && fragment.element_children.first.name == "article" &&
        fragment.css("h1").size == 1 && fragment.at_css("h1").text.strip.present? &&
        actual.none?(nil) && actual.sort == positions.sort
      raise StudyDocument::InvalidContent, "The study map must include each real lesson once."
    end
  end

  def html = fragment.to_html

  # Generated CSS belongs to this isolated document, never the app's DOM.
  def srcdoc
    %(<html><head><meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'"><meta name="viewport" content="width=device-width, initial-scale=1"></head><body>#{html}<style>:root { #{PALETTE.map { |name, color| "--#{name}: #{color}" }.join("; ")} } html, body { margin: 0; background: var(--background) !important; } body > article { width: 100% !important; max-width: none !important; margin: 0 !important; background: var(--background) !important; box-sizing: border-box; } body > article svg { display: block; width: min(100%, 820px) !important; height: auto !important; margin-inline: auto; }</style></body></html>)
  end
end
