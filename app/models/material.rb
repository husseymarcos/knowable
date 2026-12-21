require "zip"

class Material < ApplicationRecord
  enum :status, { pending: "pending", processing: "processing", ready: "ready", error: "error" }, validate: true

  belongs_to :course
  has_many :material_chunks, dependent: :destroy
  has_one_attached :file

  include Generatable

  before_destroy { course.index.remove(self) }

  validate :acceptable_file

  def pdf?
    file.attached? && (file.content_type == "application/pdf" || file.filename.to_s.downcase.end_with?(".pdf"))
  end

  def pptx?
    file.attached? && (file.content_type == Material::Intake::PPTX_TYPE || Material::Intake.pptx_name?(filename))
  end

  def thumbnail
    return file.preview(resize_to_fill: [ 480, 640 ]) if pdf? && file.previewable?
    return unless pptx?

    file.blob.preview_image.variant(resize_to_limit: [ 480, 640 ]) if file.blob.preview_image.attached?
  end

  def prepare_thumbnail!
    extract_slide_preview if pptx? && !file.blob.preview_image.attached? && !file.blob.metadata["pptx_thumbnail_checked"]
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

  def display_name
    File.basename(filename, File.extname(filename))
  end

  def process!
    SyncCourseLearningPathJob.perform_later(course) if course.index.index(self)
  end

  def generate! = process!

  def generate_later
    super
    PrepareMaterialPreviewJob.perform_later(self) if pptx?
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
