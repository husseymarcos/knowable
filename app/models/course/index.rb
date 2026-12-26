class Course::Index
  CHUNK_SIZE = 1_500
  CHUNK_OVERLAP = 200
  CHUNK_STEP = CHUNK_SIZE - CHUNK_OVERLAP
  private_constant :CHUNK_STEP

  Source = Data.define(:material_id, :filename)
  Notes = Data.define(:text, :sources)
  TextChunk = Data.define(:material_id, :content, :position, :page)

  attr_reader :course, :embeddings

  def self.chunk_segments(segments)
    segments.flat_map { |segment| chunk_segment(segment) }
  end

  def initialize(course, embeddings: Ai::Embeddings)
    @course = course
    @embeddings = embeddings
  end

  def index(material)
    material.run!(:processing) do
      chunks = chunks_for(material)
      vectors = embeddings.embed(chunks.map { |item| item[:content] })

      material.publish! do
        remove(material)
        store_chunks(material, chunks, vectors)
      end
    end
  end

  def remove(material)
    chunk_ids = material.material_chunks.pluck(:id)
    return if chunk_ids.empty?

    VectorStore.remove_chunks(chunk_ids)
    material.material_chunks.delete_all
  end

  def search(query, limit: 10)
    return [] if query.blank?

    vector = embeddings.embed([ query ]).first
    chunk_ids = VectorStore.nearest(vector, course.id, k: limit)
    course.material_chunks.where(id: chunk_ids).includes(material: { file_attachment: :blob }).in_order_of(:id, chunk_ids)
  end

  def notes_for(material_ids)
    return Notes.new(text: "", sources: []) if material_ids&.empty?

    chunks = notes_chunks(material_ids)
    filenames = material_filenames(chunks.map(&:material_id).uniq)
    Notes.new(text: pages(chunks, filenames).join("\n\n---\n\n"), sources: sources(chunks, filenames))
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

    def store_chunks(material, chunks, vectors)
      rows = chunks.map { |attributes| attributes.merge(course_id: course.id) }
      vectors_by_location = chunks.zip(vectors).to_h do |attributes, vector|
        [ [ attributes[:page], attributes[:position] ], vector ]
      end
      rows.each_slice(500) do |batch|
        inserted = material.material_chunks.insert_all!(batch, returning: %w[id page position])
        vector_rows = inserted.rows.map do |id, page, position|
          { chunk_id: id, course_id: course.id, embedding: vectors_by_location.fetch([ page, position ]) }
        end
        VectorStore.store_all!(vector_rows)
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
