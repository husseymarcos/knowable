class Course::Index
  CHUNK_SIZE = 1_500
  CHUNK_OVERLAP = 200
  CHUNK_STEP = CHUNK_SIZE - CHUNK_OVERLAP
  PAGE_SEPARATOR = "\n\n---\n\n"
  private_constant :CHUNK_STEP

  Source = Data.define(:material_id, :filename)
  Notes = Data.define(:text, :sources)
  TextChunk = Data.define(:material_id, :content, :position, :page)

  attr_reader :course

  def self.chunk_segments(segments)
    segments.flat_map { |segment| chunk_segment(segment) }
  end

  def initialize(course)
    @course = course
  end

  def index(material)
    material.run!(:processing) do
      chunks = chunks_for(material)

      material.publish! do
        remove(material)
        store_chunks(material, chunks)
      end
    end
  end

  def remove(material)
    chunk_ids = material.material_chunks.pluck(:id)
    return if chunk_ids.empty?

    VectorStore.remove_chunks(chunk_ids)
    material.material_chunks.delete_all
  end

  def notes_for(material_ids)
    return Notes.new(text: "", sources: []) if material_ids&.empty?

    chunks = notes_chunks(material_ids)
    filenames = material_filenames(chunks.map(&:material_id).uniq)
    Notes.new(text: pages(chunks, filenames).join(PAGE_SEPARATOR), sources: sources(chunks, filenames))
  end

  # True only when the text notes_for would build for these materials is
  # provably at most `limit` characters long. False means the bound could
  # not prove it fits, not that the built text is over the limit: callers
  # that need an exact decision must build the text and measure it.
  #
  # The bound sums chunk lengths in SQL (no content leaves the database)
  # and adds the most notes_for can add on top of the joined chunk
  # contents: a "Source:" header line per page group, a "Page:" header
  # line and a join newline where present, a "\n\n" stitch separator for
  # every chunk after the first on a page, and a PAGE_SEPARATOR between
  # page groups. De-overlap in stitch_page_chunks only removes text, so
  # ignoring it keeps the total an upper bound on the built length.
  def notes_within_limit?(material_ids, limit)
    ids = material_ids || course.materials.ready.ids
    return true if ids.empty?

    groups = course.material_chunks.where(material_id: ids)
      .group(:material_id, :page)
      .pluck(Arel.sql("SUM(LENGTH(material_chunks.content))"), Arel.sql("COUNT(*)"), :material_id, :page)
    return true if groups.empty?

    filenames = material_filenames(groups.map { |group| group[2] }.uniq)
    total = 0
    groups.each do |content_length, chunk_count, material_id, page|
      total += "Source: ".length + filenames.fetch(material_id, "").length
      total += "\nPage: ".length + page.to_s.length if page
      total += 1 + content_length.to_i + (2 * (chunk_count - 1))
      return false if total > limit
    end
    total + (PAGE_SEPARATOR.length * (groups.length - 1)) <= limit
  end

  class << self
    private
      def chunk_segment(segment)
        text = segment[:text].to_s.strip
        return [] if text.empty?

        multibyte?(text) ? multibyte_chunks(text, segment[:page]) : character_chunks(text, segment[:page])
      end

      def multibyte?(text)
        text.encoding == Encoding::UTF_8 && !text.ascii_only? && text.valid_encoding?
      end

      def multibyte_chunks(text, page)
        chunks = []
        byte_offset = 0
        while byte_offset < text.bytesize
          window = text.byteslice(byte_offset, CHUNK_SIZE * 4)
          chunks << { content: window.slice(0, CHUNK_SIZE), position: chunks.size * CHUNK_STEP, page: page }
          byte_offset += window.slice(0, CHUNK_STEP).bytesize
        end
        chunks
      end

      def character_chunks(text, page)
        (0...text.length).step(CHUNK_STEP).map do |position|
          { content: text.slice(position, CHUNK_SIZE), position: position, page: page }
        end
      end
  end

  private
    def chunks_for(material)
      segments = Material::Extraction.new(material.file).extract_segments
      chunks = self.class.chunk_segments(segments)
      raise Generatable::UserError, "No readable text could be extracted from this file" if chunks.empty?

      chunks
    end

    # Embeddings are intentionally not computed here: nothing reads chunk
    # vectors, so indexing spends nothing on the embedding API or vector
    # writes. If vector retrieval ships, backfill chunk_embeddings from
    # the stored chunk content.
    def store_chunks(material, chunks)
      rows = chunks.map { |attributes| attributes.merge(course_id: course.id) }
      rows.each_slice(500) do |batch|
        material.material_chunks.insert_all!(batch)
      end
    end

    def notes_chunks(material_ids)
      ids = material_ids || course.materials.ready.ids
      course.material_chunks.where(material_id: ids)
        .order(:material_id, :page, :position, :id)
        .pluck(:material_id, :page, :position, :content)
        .map do |material_id, page, position, content|
          TextChunk.new(material_id: material_id, content: content, position: position, page: page)
        end
    end

    def material_filenames(material_ids)
      ActiveStorage::Attachment
        .where(record_type: Material.polymorphic_name, record_id: material_ids, name: "file")
        .joins(:blob)
        .pluck(:record_id, "active_storage_blobs.filename")
        .to_h { |material_id, filename| [ material_id, ActiveStorage::Filename.new(filename).to_s ] }
    end

    def pages(chunks, filenames)
      chunks.group_by { |chunk| [ chunk.material_id, chunk.page ] }.map do |(material_id, page), group|
        page_text(group, page, filenames.fetch(material_id, ""))
      end
    end

    def page_text(group, page, filename)
      [ "Source: #{filename}", ("Page: #{page}" if page), stitch_page_chunks(group) ].compact.join("\n")
    end

    def stitch_page_chunks(group)
      previous = nil
      previous_length = 0
      written = false
      group.each_with_object([]) do |chunk, pieces|
        content = chunk.content
        length = content.length
        offset = previous && chunk.position - previous.position
        overlap = previous_length - offset if offset&.positive?
        prefix = content[0, overlap] if overlap&.between?(0, length)

        if prefix && (overlap.zero? || previous.content.end_with?(prefix))
          pieces << (overlap.zero? ? content : content.byteslice(prefix.bytesize, content.bytesize - prefix.bytesize))
        else
          pieces << "\n\n" if written
          pieces << content
        end

        written ||= !content.empty?
        previous = chunk
        previous_length = length
      end.join
    end

    def sources(chunks, filenames)
      chunks.group_by(&:material_id).map do |material_id, _group|
        Source.new(material_id: material_id, filename: filenames.fetch(material_id, ""))
      end
    end
end
