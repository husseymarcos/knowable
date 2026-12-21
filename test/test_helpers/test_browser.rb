module TestBrowser
  def self.with_page
    page = browser.create_page
    yield page
  ensure
    page&.close
  end

  def self.browser
    return @browser if @browser && @pid == Process.pid

    @pid = Process.pid
    @browser = Ferrum::Browser.new(timeout: 30, process_timeout: 30, browser_options: { "no-sandbox" => nil, "disable-dev-shm-usage" => nil })
    pid = @pid
    browser = @browser
    at_exit { browser.quit if Process.pid == pid }
    @browser
  end
end
