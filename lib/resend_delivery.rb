require "json"
require "net/http"
require "uri"

# Action Mailer delivery method posting to the Resend HTTP API.
# Mirrors the payload shape the resend gem built: formatted addresses,
# custom headers/tags passed through, text/html parts split out.
class ResendDelivery
  class Error < StandardError; end

  IGNORED_HEADERS = %w[
    cc bcc from reply-to to subject mime-version
    html text content-type content-transfer-encoding tags scheduled_at
    headers options
  ].freeze

  class << self
    attr_writer :api_key, :transport

    def api_key
      @api_key ||= Rails.application.credentials.dig(:resend, :api_key)
    end

    # Callable receiving (payload, api_key) and returning a parsed Hash.
    # The test seam; production posts to api.resend.com.
    def transport
      @transport ||= method(:post_to_resend)
    end

    def post_to_resend(payload, key)
      uri = URI("https://api.resend.com/emails")
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = true
      request = Net::HTTP::Post.new(uri.request_uri, "Authorization" => "Bearer #{key}", "Content-Type" => "application/json")
      request.body = payload.to_json
      response = http.request(request)
      parsed = JSON.parse(response.body) rescue {}
      raise Error, "Resend API error #{response.code}: #{response.body.to_s[0, 200]}" unless response.is_a?(Net::HTTPSuccess)

      parsed
    end
  end

  def initialize(settings = {})
    @settings = settings || {}
  end

  def deliver!(mail)
    key = @settings[:api_key] || @settings["api_key"] || self.class.api_key
    raise Error, "Make sure your API Key is set" if key.blank?

    response = self.class.transport.call(build_params(mail), key)
    mail.message_id = response["id"] || response[:id]
    response
  end

  def build_params(mail)
    params = {
      "from" => from_address(mail),
      "to" => recipients(mail, :to),
      "subject" => mail.subject
    }
    params["cc"] = recipients(mail, :cc) if mail.cc.present?
    params["bcc"] = recipients(mail, :bcc) if mail.bcc.present?
    params["reply_to"] = recipients(mail, :reply_to) if mail.reply_to.present?
    headers = custom_headers(mail)
    params["headers"] = headers if headers.any?
    params["tags"] = mail[:tags].unparsed_value if mail[:tags].present?
    params["attachments"] = attachments(mail) if mail.attachments.present?
    params.merge!(contents(mail))
    params
  end

  private
    def from_address(mail)
      return mail.from.first if mail[:from].nil?

      formatted = mail[:from].formatted
      formatted.is_a?(Array) ? formatted.first : formatted.to_s
    end

    def recipients(mail, name)
      field = mail[name]
      return field.formatted if field.respond_to?(:formatted)

      mail.public_send(name)
    end

    def custom_headers(mail)
      headers = {}
      mail.header_fields.each do |field|
        headers[field.name.to_s] = field.unparsed_value unless IGNORED_HEADERS.include?(field.name.downcase)
      end
      if mail[:headers].present?
        mail[:headers].unparsed_value.each { |name, value| headers[name.to_s] = value }
      end
      headers.delete_if { |_, value| value.nil? }
    end

    def attachments(mail)
      mail.attachments.map do |part|
        attachment = { "filename" => part.filename, "content" => part.body.decoded.bytes }
        attachment["content_id"] = part.cid if part.inline?
        attachment
      end
    end

    def contents(mail)
      case mail.mime_type
      when "text/plain" then { "text" => mail.body.decoded }
      when "text/html" then { "html" => mail.body.decoded }
      when "multipart/alternative", "multipart/mixed", "multipart/related"
        {}.tap do |contents|
          contents["text"] = mail.text_part.decoded if mail.text_part
          contents["html"] = mail.html_part.decoded if mail.html_part
        end
      else
        {}
      end
    end
end
