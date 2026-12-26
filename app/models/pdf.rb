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
    # Finished PDFs are stored, so renders are rare. An idle Chrome holds over
    # 100 MB; starting one again takes about a second.
    IDLE_TIMEOUT = 60

    def initialize(idle_timeout: IDLE_TIMEOUT)
      @idle_timeout = idle_timeout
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
          quit_when_idle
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
        quit_at_exit
        @browser
      end

      def quit_at_exit
        return if @exit_hook_pid == @pid

        @exit_hook_pid = pid = @pid
        at_exit { @browser&.quit if Process.pid == pid }
      end

      # Called with the mutex held. One thread waits out the idle time and ends
      # with the browser, so an unused process keeps neither.
      def quit_when_idle
        @last_used_at = monotonic_now
        return if @idle_watcher&.alive?

        @idle_watcher = Thread.new do
          while (remaining = quit_or_time_left)
            sleep remaining
          end
        end
      end

      def quit_or_time_left
        @mutex.synchronize do
          remaining = @last_used_at + @idle_timeout - monotonic_now
          return remaining if remaining.positive?

          reset_browser
          @idle_watcher = nil
        end
      end

      def monotonic_now = Process.clock_gettime(Process::CLOCK_MONOTONIC)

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
