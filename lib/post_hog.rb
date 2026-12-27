require "json"
require "net/http"
require "uri"

# Minimal PostHog ingestion client: explicit capture/identify calls are
# batched on a background thread and POSTed to the /batch/ endpoint.
# Exception / ActiveJob auto-instrumentation from the Rails
# integration are not reproduced; the browser snippet in
# layouts/_analytics still covers client-side events.
module PostHog
  BATCH_SIZE = 100
  FLUSH_INTERVAL = 2

  class << self
    attr_accessor :api_key, :host

    def enabled?
      api_key.present?
    end

    def capture(distinct_id:, event:, properties: {})
      enqueue(
        "event" => event.to_s,
        "distinct_id" => distinct_id.to_s,
        "properties" => properties.transform_keys(&:to_s),
        "timestamp" => Time.now.utc.iso8601
      )
    end

    def identify(distinct_id:, properties: {})
      enqueue(
        "event" => "$identify",
        "distinct_id" => distinct_id.to_s,
        "properties" => { "$set" => properties.transform_keys(&:to_s) },
        "timestamp" => Time.now.utc.iso8601
      )
    end

    def enqueue(event)
      queue << event if enabled?
      nil
    end

    def queue
      @queue ||= Queue.new.tap { worker }
    end

    def worker
      @worker ||= Thread.new do
        loop do
          batch = drain_batch
          post_batch(batch) unless batch.empty?
        end
      end
    end

    def drain_batch
      batch = []
      deadline = Time.now + FLUSH_INTERVAL
      while batch.size < BATCH_SIZE
        remaining = deadline - Time.now
        break if batch.any? && remaining <= 0

        begin
          batch << queue.pop(timeout: batch.empty? ? FLUSH_INTERVAL : [ remaining, 0 ].min)
        rescue ThreadError
          break
        end
      end
      batch
    end

    def post_batch(batch)
      uri = URI.join("#{host.to_s.sub(%r{/\z}, "")}/", "batch/")
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = uri.scheme == "https"
      http.open_timeout = 5
      http.read_timeout = 10
      request = Net::HTTP::Post.new(uri.request_uri, "Content-Type" => "application/json")
      request.body = { "api_key" => api_key, "batch" => batch }.to_json
      response = http.request(request)
      Rails.logger.warn("[posthog] batch rejected: #{response.code}") unless response.is_a?(Net::HTTPSuccess)
    rescue => error
      Rails.logger.warn("[posthog] batch failed: #{error.class}: #{error.message}")
    end
  end
end
