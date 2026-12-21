class GenerateStudyPathPresentationJob < ApplicationJob
  queue_as :background
  discard_on ActiveJob::DeserializationError
  retry_on StandardError, wait: :polynomially_longer, attempts: 3 do |job, error|
    path, milestones = job.arguments
    path.presentation.failed!(milestones)
  end

  def perform(path, milestones)
    path.presentation.generate!(milestones)
  end
end
