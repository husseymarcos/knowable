# The coursework a generated document cites, as { filename => Material }. The filename
# is the one the prose uses; the material is the one it came from, recorded when the
# document was generated. A filename shared by two materials stays unlinked, because
# the prose cannot say which one it meant.
#
# One resolution owns all three jobs that used to be split across models and
# helpers: resolving references to materials (with caller-loaded materials
# reused instead of reloaded), deriving the { filename => material_id } a
# reader cache key needs without loading materials on a cache hit, and
# rewriting cited filenames in HTML into links through a caller's URL builder.
module SourceCitations
  # How many words of a filename survive into the prose. Past this the label stops being scannable
  # and the full name belongs in the link's title and at the destination.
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
    # ponytail: citations within one text node; use structured source IDs if generation changes format.
    citation = /(?<![\p{L}\p{N}_.\/-])(?<filename>#{filenames})(?![\p{L}\p{N}_-])(?<page_text>,\s*(?i:pp?\.|páginas?|pages?)\s*(?<page>[1-9]\d*)(?:\s*[-–]\s*[1-9]\d*)?)?/
    # A source often appears repeatedly. Reuse its link only within this call,
    # where references are fixed; preserve the exact page label.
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

  # A stored filename interrupts a sentence, so the citation shows a short readable label and
  # keeps the page reference. The full filename stays on the link's title and at the destination.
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

  # The resolution of one document's recorded references, shared by its
  # render path (full materials) and its cache key (ids only). Memoized as a
  # unit: ids derive from the full references when those were resolved, and
  # otherwise resolve with one ids-only query and no attachment/blob preloads
  # — the recorded filename and the course-scoped id set decide every entry,
  # blank and ambiguous filenames included — so a cache hit loads no Material.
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

    # Shared filter/group logic for both paths: the block yields the value for a
    # material id (a Material on the full path, its id on the narrow path) or nil
    # when the material is gone or belongs to another course. Blank filenames and
    # missing materials drop out before grouping, so a filename left with one
    # surviving match stays linked and a shared filename stays unlinked.
    def self.entries(references)
      entries = references.filter_map do |reference|
        filename = reference["filename"].to_s
        value = yield(reference["material_id"])
        [ filename, value ] if filename.present? && value
      end.group_by(&:first).select { |_, matches| matches.one? }.transform_values { |matches| matches.first.last }
    end
  end
end
