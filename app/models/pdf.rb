# Turns printable HTML into PDF bytes. Ferrum drives Chrome in production; tests
# substitute an adapter, so the print markup can be asserted without a browser.
module Pdf
  extend AdapterSwappable

  class Error < StandardError; end

  class FerrumAdapter
    BROWSER_OPTIONS = {
      timeout: 30,
      process_timeout: 30,
      browser_options: { "no-sandbox" => nil, "disable-dev-shm-usage" => nil }
    }.freeze

    def initialize
      @mutex = Mutex.new
      @browser = nil
      @pid = nil
    end

    def render(html, footer_template: nil, header_template: "<span></span>")
      @mutex.synchronize do
        page = browser.create_page
        begin
          page.network.intercept
          page.on(:request) { |request| request.abort }
          page.content = html
          page.pdf(encoding: :binary, prefer_css_page_size: true, print_background: true,
            display_header_footer: true, header_template:, footer_template:)
        ensure
          page&.close
        end
      end
    rescue Ferrum::Error => error
      @mutex.synchronize { reset_browser }
      raise Error, error.message
    end

    private
      def browser
        return @browser if @browser && @pid == Process.pid

        @pid = Process.pid
        @browser = Ferrum::Browser.new(**BROWSER_OPTIONS)
        pid = @pid
        instance = @browser
        at_exit { instance.quit if Process.pid == pid }
        @browser
      end

      def reset_browser
        @browser&.quit
      rescue StandardError
        nil
      ensure
        @browser = nil
        @pid = nil
      end
  end

  class FakeAdapter
    def render(html, **)
      "%PDF-1.4\n% #{html.bytesize} bytes of printable study notes\n"
    end
  end

  mattr_accessor :adapter, default: FerrumAdapter.new

  def self.render(html, **options)
    adapter.render(html, **options)
  end
end
