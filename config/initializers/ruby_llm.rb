RubyLLM.configure do |config|
  config.openai_api_key = Rails.application.credentials.dig(:openai, :api_key)
  config.default_model = "gpt-6-luna"
  config.default_embedding_model = "text-embedding-3-small"
  config.logger = Rails.logger
  config.request_timeout = 120
end
