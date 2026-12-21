require "test_helper"

class UniqueDomIdsTest < ActiveSupport::TestCase
  Page = Struct.new(:media_type, :body)
  Request = Struct.new(:request_method, :path)

  test "a page that repeats an id fails with the id and path" do
    error = assert_raises(Minitest::Assertion) { check('<input id="date"><p id="note"></p><input id="date">') }

    assert_equal "GET /calendar repeats HTML ids: date", error.message
  end

  test "unique ids, template contents and non-HTML responses pass" do
    assert_nil check('<p id="note"></p><template><p id="note"></p></template>')
    assert_nil check('<p id="note"></p><p id="note"></p>', media_type: "text/vnd.turbo-stream.html")
  end

  private
    def check(body, media_type: "text/html")
      session = Object.new.extend(UniqueDomIds)
      page = Page.new(media_type, body)
      session.define_singleton_method(:response) { page }
      session.define_singleton_method(:request) { Request.new("GET", "/calendar") }
      session.send(:check_unique_dom_ids)
    end
end
