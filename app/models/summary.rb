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
    return { preview: preview, section_count: section_count, reading_minutes: reading_minutes } unless persisted?

    Rails.cache.fetch([ "summary-card-meta-v1", cache_key_with_version ], expires_in: 7.days) do
      { preview: preview, section_count: section_count, reading_minutes: reading_minutes }
    end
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
  end

  def citation_references
    ids = source_material_ids.presence || (course.materials.ready.ids unless extra_request.present?) || []
    references = course.materials.where(id: ids).joins(:file_attachment).with_attached_file.map do |material|
      { "material_id" => material.id, "filename" => material.filename }
    end
    SourceCitations.lookup(course, references)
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
