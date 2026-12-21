class GenerateJob < ApplicationJob
  discard_on ActiveJob::DeserializationError

  def perform(record)
    record.generate!
  end

  def retry_job(options = {})
    record = arguments.first
    record.prepare_transient_retry! if record.respond_to?(:prepare_transient_retry!)
    super
  end
end
