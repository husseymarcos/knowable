class Material < ApplicationRecord
  enum :status, { pending: "pending", processing: "processing", ready: "ready", error: "error" }, validate: true

  belongs_to :course
  has_many :material_chunks, dependent: :destroy
  has_one_attached :file

  include Generatable

  # Set before save by the onboarding upload door (see Material::Intake). Defaults off, so a
  # console or course-creation create! never pays for a PPTX thumbnail nobody renders.
  attr_accessor :preview_requested

  before_destroy(prepend: true) { course.index.remove(self) }

  validate :acceptable_file

  def pdf?
    file.attached? && (file.content_type == "application/pdf" || file.filename.to_s.downcase.end_with?(".pdf"))
  end

  def pptx?
    file.attached? && (file.content_type == Material::Intake::PPTX_TYPE || Material::Intake.pptx_name?(filename))
  end

  # Onboarding tiles ask every PPTX blob whether a preview exists; preload those
  # attachments once for a loaded shelf instead of probing per deck.
  def self.preload_preview_images(materials)
    blobs = materials.select(&:pptx?).filter_map { |material| material.file.blob }
    ActiveRecord::Associations::Preloader.new(records: blobs, associations: :preview_image_attachment).call if blobs.any?
    materials
  end

  def thumbnail
    return file.preview(resize_to_fill: [ 480, 640 ]) if pdf? && file.previewable?
    return unless pptx?

    file.blob.preview_image.variant(resize_to_limit: [ 480, 640 ]) if file.blob.preview_image.attached?
  end

  def prepare_thumbnail!
    extract_slide_preview if pptx? && !file.blob.preview_image.attached? && !file.blob.metadata["pptx_thumbnail_checked"]
  end

  def preview_requested?
    preview_requested.present? || (file.attached? && file.blob.metadata["preview_requested"] == true)
  end

  # Mirrors the transient flag into blob metadata (no column needed), so a material reloaded
  # for retry_later still knows its upload door asked for a thumbnail.
  def persist_preview_request!
    self.preview_requested = true
    file.blob.update!(metadata: file.blob.metadata.merge("preview_requested" => true)) if file.attached?
  end

  def file_type
    return "PDF" if pdf?
    return "DOCX" if file.content_type&.include?("wordprocessingml")
    return "PPTX" if pptx?

    "TXT"
  end

  def filename
    file.filename.to_s
  end

  # The filename without its extension, as the plan cites it: shared by
  # display_name and the materials polling digest, which reads blob
  # filenames from a pluck without loading records.
  def self.stub_name(filename)
    File.basename(filename.to_s, File.extname(filename.to_s))
  end

  def display_name = self.class.stub_name(filename)

  def process!
    SyncCourseLearningPathJob.perform_later(course) if course.index.index(self)
  end

  def generate! = process!

  def generate_later
    super
    PrepareMaterialPreviewJob.perform_later(self) if pptx? && preview_requested?
  end

  private
    def extract_slide_preview
      file.open do |tempfile|
        Zip::File.open(tempfile.path) do |archive|
          entry = archive.entries.find { |item| item.name.match?(%r{\AdocProps/thumbnail\.(jpe?g|png)\z}i) }
          if entry && entry.size <= 5.megabytes
            image = entry.get_input_stream.read(5.megabytes + 1)
            content_type = Marcel::MimeType.for(StringIO.new(image))
            if image.bytesize <= 5.megabytes && %w[ image/jpeg image/png ].include?(content_type)
              file.blob.preview_image.attach(io: StringIO.new(image), filename: File.basename(entry.name), content_type: content_type)
            end
          end
        end
      end
      file.blob.update!(metadata: file.blob.metadata.merge("pptx_thumbnail_checked" => true))
    rescue Zip::Error
      file.blob.update!(metadata: file.blob.metadata.merge("pptx_thumbnail_checked" => true))
    end

    def acceptable_file
      unless file.attached?
        errors.add(:file, "must be attached")
        return
      end

      reason = Material::Intake.rejection(name: filename, content_type: file.blob.content_type, size: file.blob.byte_size)
      errors.add(:file, Material::Intake.message_for(reason)) if reason
    end
end
