class PrepareMaterialPreviewJob < ApplicationJob
  discard_on ActiveJob::DeserializationError
  retry_on ActiveStorage::FileNotFoundError, wait: 5.seconds, attempts: 3

  def perform(material)
    material.prepare_thumbnail!
  end
end
