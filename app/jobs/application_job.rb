class ApplicationJob < ActiveJob::Base
  TRANSIENT_ERRORS = [
    ActiveRecord::StatementTimeout,
    Ai::OpenAi::RateLimitError,
    Ai::OpenAi::ServerError,
    Ai::OpenAi::ConnectionError
  ].freeze

  retry_on ActiveRecord::Deadlocked, wait: :polynomially_longer, attempts: 3
  retry_on(*TRANSIENT_ERRORS, wait: :polynomially_longer, attempts: 3)
end
