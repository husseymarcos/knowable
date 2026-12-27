# Keep Rails' Vips metadata and EXIF handling with our custom variant processor.
class MaterialImageAnalyzer < ActiveStorage::Analyzer::ImageAnalyzer::Vips
  def self.accept?(blob)
    blob.image?
  end
end

class MaterialThumbnailTransformer < ActiveStorage::Transformers::Transformer
  def transform(file, format:)
    case transformations
    in { resize_to_fill: [width, height], **nil }
      options = { crop: :centre }
    in { resize_to_limit: [width, height], **nil }
      options = { size: :down }
    else
      raise ArgumentError, "Unsupported thumbnail transformation"
    end

    image = Vips::Image.thumbnail(file.path, width, height: height, **options)
    Tempfile.create([ "thumbnail", ".#{format}" ]) do |output|
      image.write_to_file(output.path)
      yield output
    end
  end
end

Rails.application.config.active_storage.analyzers.replace(
  [ MaterialImageAnalyzer, ActiveStorage::Analyzer::VideoAnalyzer, ActiveStorage::Analyzer::AudioAnalyzer ]
)
