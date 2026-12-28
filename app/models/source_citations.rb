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

  def self.link_html(html, references:, &url_builder)
    return html.to_s if references.empty?

    filenames = Regexp.union(references.keys.sort_by { |name| -name.length })
    citation = citation_pattern(filenames)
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

  def self.citation_pattern(filenames)
    /(?<![\p{L}\p{N}_.\/-])(?<filename>#{filenames})(?![\p{L}\p{N}_-])(?<page_text>,\s*(?i:pp?\.|páginas?|pages?)\s*(?<page>[1-9]\d*)(?:\s*[-–]\s*[1-9]\d*)?)?/
  end
  private_class_method :citation_pattern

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
      @material_references = nil
      @material_ids = nil
    end

    def references
      @material_references ||= resolve_material_references
    end

    def reference_ids
      @material_ids ||= if @material_references
        @material_references.transform_values(&:id)
      else
        resolve_material_ids
      end
    end

    private
      def resolve_material_references
        return {} if @references.empty?

        materials = @materials || @course.materials.where(id: @references.map { |reference| reference["material_id"] }).includes(file_attachment: :blob)
        materials_by_id = materials.index_by(&:id)
        entries { |material_id| materials_by_id[material_id] }
      end

      def resolve_material_ids
        return {} if @references.empty?

        existing_ids = @course.materials.where(id: @references.map { |reference| reference["material_id"] }).pluck(:id).to_set
        entries { |material_id| material_id if existing_ids.include?(material_id) }
      end

      def entries
        @references.filter_map do |reference|
          filename = reference["filename"].to_s
          value = yield(reference["material_id"])
          [ filename, value ] if filename.present? && value
        end.group_by(&:first).select { |_, matches| matches.one? }.transform_values { |matches| matches.first.last }
      end
  end
end
