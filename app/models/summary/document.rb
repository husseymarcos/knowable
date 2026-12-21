class Summary::Document
  attr_reader :raw

  def initialize(content = nil)
    @raw = content || {}
  end

  def sections
    @sections ||= raw.fetch("sections", []).map { |s| Section.new(s) }
  end

  def section_count
    sections.size
  end

  def sources
    raw.fetch("sources", [])
  end

  def preview
    raw["intro"].presence || sections.flat_map(&:blocks).filter_map(&:preview_text).first
  end

  def reading_minutes
    words = sections.sum { |s| s.blocks.sum(&:word_count) }
    [ (words / 200.0).round, 1 ].max
  end

  class Section
    attr_reader :heading, :blocks

    def initialize(data = {})
      @heading = data.fetch("heading", "")
      @blocks = data.fetch("blocks", []).map { |b| Block.new(b) }
    end
  end

  class Block
    KINDS = {
      "prose" => { partial: "prose" },
      "highlight" => { partial: "highlight" },
      "key_points" => { partial: "key_points" },
      "steps" => { partial: "sequence" },
      "timeline" => { partial: "sequence" },
      "flow" => { partial: "flow" },
      "comparison" => { partial: "comparison" },
      "table" => { partial: "table" },
      "code" => { partial: "code" },
      "callout" => { partial: "callout", css: "summary-insight", title: "Key idea" },
      "bar_chart" => { partial: "bar_chart" },
      "line_chart" => { partial: "bar_chart" },
      "concept_map" => { partial: "concept_map" },
      "example" => { partial: "callout", css: "summary-example", title: "Example" },
      "misconception" => { partial: "callout", css: "summary-misconception", title: "Common misconception" },
      "questions" => { partial: "questions", title: "Check your understanding" }
    }.freeze

    DEFAULT_KIND = "prose"

    attr_reader :kind, :title, :body, :actors, :columns, :language

    def initialize(data = {})
      @data = data
      @kind = KINDS.key?(data["kind"]) ? data["kind"] : DEFAULT_KIND
      @title = data["title"]
      @language = data["language"]
      @body = Array(data["body"])
      @actors = Array(data["actors"])
      @columns = Array(data["columns"])
    end

    def partial
      KINDS[kind][:partial]
    end

    def css_class
      KINDS[kind][:css]
    end

    def callout_title
      title.presence || KINDS[kind][:title]
    end

    def code
      body.join("\n")
    end

    def entries
      @entries ||= @data.fetch("entries", []).map { |e| Entry.new(e) }
    end

    def word_count
      entry_text = entries.flat_map do |entry|
        %w[table comparison].include?(kind) ? [ entry.label, *entry.cells ] : entry.reading_text
      end
      ([ title, *actors, *columns, *body ] + entry_text).compact.sum { |t| t.to_s.split.size }
    end

    def preview_text
      body.first.presence || entries.first&.detail.presence
    end

    def chart = @chart ||= Chart.new(self)
    def key_points = @key_points ||= KeyPoints.new(self)
    def sequence = @sequence ||= Sequence.new(self)
    def concept_map = @concept_map ||= ConceptMap.new(self)

    class Chart
      def initialize(block)
        @block = block
      end

      def entries
        @entries ||= @block.entries.filter_map do |entry|
          value = Float(entry.detail, exception: false)
          next unless value&.finite? && value >= 0

          { label: entry.label, detail: entry.detail, value: value, note: entry.note }
        end
      end

      def max
        @max ||= [ entries.map { |entry| entry[:value] }.max || 0, 1 ].max
      end

      def points
        entries.each_with_index.map do |entry, index|
          x = 30 + index * 540.0 / [ entries.size - 1, 1 ].max
          y = 190 - entry[:value] / max * 160
          [ x.round(2), y.round(2) ]
        end
      end
    end

    class KeyPoints
      def initialize(block)
        @block = block
      end

      def lead
        body.first if entries.empty? && body.first&.match?(/:\s*\z/)
      end

      def items
        explicit = entries.map { |entry| { label: entry.label, detail: entry.detail } }
        points = lead ? body.drop(1) : body
        explicit + points.map { |point| { label: point.sub(/\A\d+[.)]\s*/, ""), detail: nil } }
      end

      private
        def body = @block.body
        def entries = @block.entries
    end

    class Sequence
      def initialize(block)
        @block = block
      end

      def entries
        @block.entries.map.with_index(1) do |entry, index|
          { index: index, label: entry.label.to_s.sub(/\A\d+[.)]\s*/, ""), detail: entry.detail }
        end
      end
    end

    class ConceptMap
      def initialize(block)
        @block = block
      end

      def links_for(entry)
        labels = @block.entries.map(&:label)
        entry.cells.select { |label| label != entry.label && labels.include?(label) }.uniq
      end
    end
  end

  class Entry
    attr_reader :label, :detail, :cells, :direction, :note

    def initialize(data = {})
      @label = data.fetch("label", "")
      @detail = data["detail"]
      @explicit_cells = Array(data["cells"]).compact_blank
      @cells = @explicit_cells.presence || (detail.present? ? [ detail.to_s ] : [])
      @direction = data["direction"]
      @note = data["note"]
    end

    def reading_text
      [ label, detail, *@explicit_cells, note ]
    end

    def back?
      direction == "back"
    end
  end
end
