class Summary < ApplicationRecord
  include Generatable
  include Localizable

  MAX_SOURCE_LENGTH = 600_000

  enum :status, { pending: "pending", generating: "generating", ready: "ready", error: "error" }, validate: true

  belongs_to :course
  has_one_attached :pdf
  has_secure_token :share_token

  scope :shared, -> { where.not(shared_at: nil) }

  normalizes :extra_request, with: ->(extra_request) { extra_request.strip }
  validates :extra_request, length: { maximum: 500 }
  validate :has_topic_or_ready_material, on: :create

  def document
    @document ||= content["html"].is_a?(String) ? HtmlDocument.new(content["html"]) : Document.new(content)
  end
  delegate :sections, :section_count, :sources, :reading_minutes, :preview, to: :document

  # Cached card metadata so listing summaries avoids re-parsing every summary's HTML.
  def card_metadata
    if @preloaded_card_metadata && @preloaded_card_metadata.first == cache_key_with_version
      return @preloaded_card_metadata.last
    end
    return compute_card_metadata unless persisted?

    Rails.cache.fetch([ "summary-card-meta-v1", cache_key_with_version ], expires_in: 7.days) do
      compute_card_metadata
    end
  end

  # Warms card metadata for already-loaded (possibly partial, content-less)
  # records in bulk: one read_multi for hits, and at most one extra query
  # loading content for just the misses, parsed on those full records.
  def self.preload_card_metadata(records)
    ready = records.select { |record| record.persisted? && record.has_attribute?(:status) && record.ready? }
    return records if ready.empty?

    keys = ready.to_h { |record| [ record, record.send(:card_metadata_cache_key) ] }
    cached = Rails.cache.read_multi(*keys.values)
    misses = []

    keys.each do |record, key|
      if cached.key?(key)
        record.send(:store_preloaded_card_metadata, cached[key])
      else
        misses << record
      end
    end
    return records if misses.empty?

    full_by_id = where(id: misses.map(&:id)).select(:id, :content, :updated_at).index_by(&:id)
    entries = {}

    misses.each do |record|
      full = full_by_id[record.id]
      next unless full

      metadata = full.card_metadata
      entries[keys[record]] = metadata
      record.send(:store_preloaded_card_metadata, metadata)
    end
    Rails.cache.write_multi(entries, expires_in: 7.days) if entries.any?

    records
  end

  def shared? = shared_at.present?
  def share! = update!(shared_at: Time.current)
  def unshare! = update!(shared_at: nil)

  def generate!
    run!(:generating) do
      notes = source_notes
      result = Ai::Summary.generate(notes.text, extra_request: extra_request, language: course.language)
      document = HtmlDocument.new(result).validate!
      publish! { update!(title: document.title, content: document.content, language: course.language) }
    end
    @document = nil
    @citations = nil
    @preloaded_card_metadata = nil
  end

  def citation_references = citations.references

  # Which materials this summary cites is its own choice (recorded ids, else
  # the course's ready materials); SourceCitations owns turning that set
  # into filename => material links.
  def citations
    @citations ||= begin
      materials =
        if source_material_ids.blank? && extra_request.blank?
          course.materials.where(id: course.materials.ready.select(:id)).joins(:file_attachment).with_attached_file.to_a
        else
          ids = source_material_ids.presence || (course.materials.ready.ids unless extra_request.present?) || []
          course.materials.where(id: ids).joins(:file_attachment).with_attached_file.to_a
        end
      references = materials.map do |material|
        { "material_id" => material.id, "filename" => material.filename }
      end
      SourceCitations.resolve(course, references, materials: materials)
    end
  end

  # Renders once per document revision, then serves the stored bytes so a repeat
  # download never starts a browser. The digest is stored with the blob so a
  # regenerated summary cannot serve stale pages.
  def printable_pdf
    key = pdf_cache_key
    return pdf.download if pdf.attached? && pdf.blob.metadata["cache_key"] == key

    bytes = PrintDocument.pdf(self)
    pdf.purge if pdf.attached?
    pdf.attach io: StringIO.new(bytes), filename: pdf_filename, content_type: "application/pdf",
      metadata: { "cache_key" => key }
    bytes
  end

  private
    def card_metadata_cache_key
      ActiveSupport::Cache.expand_cache_key([ "summary-card-meta-v1", cache_key_with_version ])
    end

    def store_preloaded_card_metadata(metadata)
      @preloaded_card_metadata = [ cache_key_with_version, metadata ]
    end

    # Computes metadata from content. A partial record selected without
    # content loads just that column so card_metadata never crashes on
    # a MissingAttributeError when preload was skipped.
    def compute_card_metadata
      unless has_attribute?(:content)
        persisted_content = self.class.select(:content).find(id).content
        @document = nil
        write_attribute(:content, persisted_content)
      end
      { preview: preview, section_count: section_count, reading_minutes: reading_minutes }
    end

    def pdf_cache_key
      ActiveSupport::Digest.hexdigest([ title, language, content ].to_json)
    end

    def pdf_filename
      "#{title.parameterize.presence || "summary"}.pdf"
    end

    def source_notes
      material_ids = source_material_ids.presence || (course.materials.ready.ids unless extra_request.present?) || []
      notes = course.index.notes_for(material_ids)

      raise Generatable::UserError, "Selected coursework is too large to summarize. Try selecting fewer materials." if notes.text.length > MAX_SOURCE_LENGTH

      notes
    end

    def has_topic_or_ready_material
      errors.add(:base, "Add a topic or processed coursework") if extra_request.blank? && !course.materials.ready.exists?
    end
end
