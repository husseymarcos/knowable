require "json"
require "net/http"
require "uri"

# Minimal OpenAI client for the two shapes this app uses: chat completions
# and embeddings. Transport failures are normalized into the error classes
# ApplicationJob retries on.
class Ai::OpenAi
  Error = Class.new(StandardError)
  RateLimitError = Class.new(Error)
  ServerError = Class.new(Error)
  ConnectionError = Class.new(Error)

  API_BASE = "https://api.openai.com/v1"
  EMBEDDING_MODEL = "text-embedding-3-small"
  REQUEST_TIMEOUT = 120
  Response = Struct.new(:content, :finish_reason, :input_tokens, :output_tokens, keyword_init: true)

  class << self
    attr_writer :api_base

    def api_base
      @api_base || API_BASE
    end

    def api_key
      ENV["OPENAI_API_KEY"] || Rails.application.credentials.dig(:openai, :api_key)
    rescue ActiveSupport::MessageEncryptor::InvalidMessage
      nil
    end

    def chat(model:, instructions:, prompt:, max_output_tokens:)
      body = post_json(
        "/chat/completions",
        {
          "model" => model,
          "messages" => [
            { "role" => "system", "content" => instructions },
            { "role" => "user", "content" => prompt }
          ],
          "max_completion_tokens" => max_output_tokens
        }
      )
      choice = body.dig("choices", 0) || {}
      usage = body["usage"] || {}
      Response.new(
        content: choice.dig("message", "content"),
        finish_reason: choice["finish_reason"]&.to_sym,
        input_tokens: usage["prompt_tokens"],
        output_tokens: usage["completion_tokens"]
      )
    end

    def embed(inputs)
      body = post_json("/embeddings", { "model" => EMBEDDING_MODEL, "input" => inputs })
      (body["data"] || []).sort_by { |entry| entry["index"] }.map { |entry| entry["embedding"] }
    end

    private
      def post_json(path, payload)
        raise Error, "OpenAI API key is not configured" if api_key.blank?

        uri = URI("#{api_base}#{path}")
        http = Net::HTTP.new(uri.host, uri.port)
        http.use_ssl = uri.scheme == "https"
        http.open_timeout = 10
        http.read_timeout = REQUEST_TIMEOUT
        request = Net::HTTP::Post.new(uri.request_uri, "Authorization" => "Bearer #{api_key}", "Content-Type" => "application/json")
        request.body = payload.to_json
        response = http.request(request)
        handle_response(response)
      rescue Error
        raise
      rescue Net::OpenTimeout, Net::ReadTimeout, Timeout::Error, IOError, SocketError,
             Errno::ECONNRESET, Errno::ECONNREFUSED, Errno::EPIPE, OpenSSL::SSL::SSLError => error
        raise ConnectionError, "OpenAI connection failed: #{error.class}"
      end

      def handle_response(response)
        return JSON.parse(response.body) if response.is_a?(Net::HTTPSuccess)

        detail = response.body.to_s[0, 300]
        case response.code.to_i
        when 429 then raise RateLimitError, "OpenAI rate limited the request (429): #{detail}"
        when 408, 409, 425, 500, 502, 503, 504 then raise ServerError, "OpenAI server error (#{response.code}): #{detail}"
        else raise Error, "OpenAI request failed (#{response.code}): #{detail}"
        end
      end
  end
end
