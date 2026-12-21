class ApplicationJob < ActiveJob::Base
  TRANSIENT_ERRORS = [
    ActiveRecord::StatementTimeout,
    RubyLLM::RateLimitError,
    RubyLLM::ServerError,
    RubyLLM::ServiceUnavailableError,
    RubyLLM::OverloadedError,
    Faraday::TimeoutError,
    Faraday::ConnectionFailed,
    Faraday::ServerError,
    Faraday::TooManyRequestsError
  ].freeze

  retry_on ActiveRecord::Deadlocked, wait: :polynomially_longer, attempts: 3
  retry_on(*TRANSIENT_ERRORS, wait: :polynomially_longer, attempts: 3)
end
