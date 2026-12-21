# Fails any integration request whose HTML page repeats an element id. Repeated ids
# break label targets, aria references and getElementById, and helpers such as
# check_box_tag derive the same id for every field that shares a name.
module UniqueDomIds
  def process(...)
    super.tap { check_unique_dom_ids }
  end

  private
    def check_unique_dom_ids
      return unless response&.media_type == "text/html" && response.body.present?

      ids = Nokogiri::HTML5(response.body).css("[id]").reject { |node| node.ancestors("template").any? }.map { |node| node["id"] }
      repeated = ids.tally.select { |_, count| count > 1 }.keys
      return if repeated.empty?

      raise Minitest::Assertion, "#{request.request_method} #{request.path} repeats HTML ids: #{repeated.join(', ')}"
    end
end

ActionDispatch::Integration::Session.prepend(UniqueDomIds)
