# The coursework a generated document cites, as { filename => Material }. The filename
# is the one the prose uses; the material is the one it came from, recorded when the
# document was generated. A filename shared by two materials stays unlinked, because
# the prose cannot say which one it meant.
module SourceCitations
  SOURCE_LABEL_WORDS = 3
  SOURCE_LABEL_MAX = 24

  def self.resolve(course, references, materials: nil)
    Resolution.new(course, references, materials: materials)
  end

  # Link the filenames an HTML fragment's prose cites, using already-resolved
  # references. The block builds each URL from (material, page:) and may
  # return nil to leave that citation as plain text. Unknown or ambiguous
  # filenames (absent from references) stay readable text.
  def self.link_html(html, references:, &url_builder)
    return html.to_s if references.empty?

    filenames = Regexp.union(references.keys.sort_by { |name| -name.length })
    citation = /(?<![\p{L}\p{N}_.\/-])(?<filename>#{filenames})(?![\p{L}\p{N}_-])(?<page_text>,\s*(?i:pp?\.|páginas?|pages?)\s*(?<page>[1-9]\d*)(?:\s*[-–]\s*[1-9]\d*)?)?/
    links = {}
    fragment = Nokogiri::HTML5.fragment(html)
    fragment.xpath(".//text()").each do |node|
      text = node.text
      next unless citation.match?(text)
      next if node.ancestors.any? { |parent| %w[a pre code].include?(parent.name) }

      offset = 0
      pieces = []
      text.to_enum(:scan, citation).each do
        match = Regexp.last_match
        material = references[match[:filename]]
        next unless material

        url = url_builder.call(material, page: match[:page])
        next unless url

        pieces << ERB::Util.html_escape(text[offset...match.begin(0)])
        pieces << (links[match[0]] ||= anchor(url: url, filename: match[:filename], label: label_for(match[:filename], match[:page_text])))
        offset = match.end(0)
      end
      next if pieces.empty?

      pieces << ERB::Util.html_escape(text[offset..])
      node.replace(pieces.join)
    end
    fragment.to_html
  end

  def self.label_for(filename, page_text = nil)
    words = File.basename(filename, File.extname(filename)).tr("_-", "  ").split
    return "Source#{page_text}" if words.empty?

    label = words.first(SOURCE_LABEL_WORDS).join(" ").sub(/\A\p{Ll}/) { |char| char.upcase }
    label = "#{label[0, SOURCE_LABEL_MAX].rstrip}…" if label.length > SOURCE_LABEL_MAX || words.size > SOURCE_LABEL_WORDS
    "#{label}#{page_text}"
  end

  def self.anchor(url:, filename:, label:)
    %(<a href="#{ERB::Util.html_escape(url.to_s)}" class="text-link" title="#{ERB::Util.html_escape(filename.to_s)}" target="_blank" rel="noopener" data-turbo="false">#{ERB::Util.html_escape(label.to_s)}</a>)
  end
  private_class_method :anchor

  class Resolution
    def initialize(course, references, materials: nil)
      @course = course
      @references = references
      @materials = materials
    end

    def references
      @resolved ||= begin
        return {} if @references.empty?

        materials = @materials || @course.materials.where(id: @references.map { |reference| reference["material_id"] }).includes(file_attachment: :blob)
        materials_by_id = materials.index_by(&:id)
        self.class.entries(@references) { |material_id| materials_by_id[material_id] }
      end
    end

    def reference_ids
      @reference_ids ||= if @resolved
        @resolved.transform_values(&:id)
      elsif @references.empty?
        {}
      else
        existing_ids = @course.materials.where(id: @references.map { |reference| reference["material_id"] }).pluck(:id).to_set
        self.class.entries(@references) { |material_id| existing_ids.include?(material_id) ? material_id : nil }
      end
    end

    def self.entries(references)
      entries = references.filter_map do |reference|
        filename = reference["filename"].to_s
        value = yield(reference["material_id"])
        [ filename, value ] if filename.present? && value
      end.group_by(&:first).select { |_, matches| matches.one? }.transform_values { |matches| matches.first.last }
    end
  end
end
