require "test_helper"

class PdfTest < ActiveSupport::TestCase
  test "the browser quits once idle and the next render starts another" do
    adapter = Pdf::FerrumAdapter.new(idle_timeout: 0.2)
    browsers = []
    launch = ->(**) { FakeBrowser.new.tap { |browser| browsers << browser } }

    Ferrum::Browser.stub(:new, launch) do
      2.times { adapter.render("<p>Force</p>") }
      assert_equal 1, browsers.size, "Back-to-back renders share a browser"
      assert_equal 0, browsers.first.quits

      wait_until { browsers.first.quits == 1 }
      adapter.render("<p>Force</p>")
      assert_equal 2, browsers.size
      wait_until { browsers.last.quits == 1 }
    end

    assert_equal [ 1, 1 ], browsers.map(&:quits)
  end

  test "a timed out render discards the browser before retrying" do
    adapter = Pdf::FerrumAdapter.new(idle_timeout: 0.1)
    failed = FakeBrowser.new
    replacement = FakeBrowser.new
    browsers = [ failed, replacement ]

    Ferrum::Browser.stub(:new, ->(**) { browsers.shift }) do
      failed.stub(:create_page, -> { raise Ferrum::TimeoutError, "page timed out" }) do
        assert_raises(Pdf::Error) { adapter.render("<p>Force</p>") }
      end

      assert_equal 1, failed.quits
      assert_equal "%PDF-1.4", adapter.render("<p>Force</p>")
      wait_until { replacement.quits == 1 }
    end
  end

  private
    def wait_until
      Timeout.timeout(5) { sleep 0.02 until yield }
    end

    class FakeBrowser
      attr_reader :quits

      def initialize = @quits = 0
      def create_page = FakePage.new
      def quit = @quits += 1
    end

    class FakePage
      attr_writer :content

      def network = self
      def intercept = nil
      def on(_event) = nil
      def pdf(**) = "%PDF-1.4"
      def close = nil
    end
end
