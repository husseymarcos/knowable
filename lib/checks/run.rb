require "fileutils"
require "tmpdir"
require "uri"

module Checks
  class Run
    attr_reader :root

    def initialize(repository)
      cache = File.join(repository, "tmp/agent-check")
      FileUtils.mkdir_p(File.join(cache, "runs"))
      @root = Dir.mktmpdir("run-", File.join(cache, "runs"))
      FileUtils.mkdir_p(File.join(root, "logs"))
      %w[rubocop bootsnap bundler xdg].each { |directory| FileUtils.mkdir_p(File.join(cache, directory)) }
      # Look before XDG_CACHE_HOME moves below.
      if (browser = downloaded_browser)
        ENV["BROWSER_PATH"] = browser
      end
      ENV.update(
        "RAILS_ENV" => "test",
        "KNOWABLE_TEST_RUN_ROOT" => root,
        "DATABASE_URL" => "sqlite3:#{URI::DEFAULT_PARSER.escape(File.join(root, 'test.sqlite3'))}",
        "RUBOCOP_CACHE_ROOT" => "#{cache}/rubocop",
        "BOOTSNAP_CACHE_DIR" => "#{cache}/bootsnap",
        "BUNDLE_USER_CACHE" => "#{cache}/bundler",
        "BUNDLER_AUDIT_DB" => "#{root}/ruby-advisory-db",
        "XDG_CACHE_HOME" => "#{cache}/xdg"
      )
    end

    def check(label, *command)
      log = File.join(root, "logs", "#{label.downcase.gsub(/[^a-z0-9]+/, '-')}.log")
      puts "RUN  #{label}"
      if system(*command, out: log, err: [ :child, :out ])
        puts "PASS #{label}"
      else
        status = $?
        exit_code = status&.exitstatus || (status&.termsig ? 128 + status.termsig : 1)
        warn "FAIL #{label} (exit #{exit_code}); #{log}"
        warn failure_excerpt(log)
        exit exit_code
      end
    end

    def failure_excerpt(log)
      lines = File.readlines(log)
      diagnostics = extract_minitest_failures(lines)
      return lines.last(20).join if diagnostics.empty?

      summary = lines.last(5).select { |line| line.match?(/\A(?:Finished in |\d+ runs, )/) }
      output = diagnostics + summary
      return output.join if output.size <= 80

      (output.first(75) + [ "... (#{output.size - 75} more diagnostic lines in #{log})\n" ] + summary).join
    end

    private
      def extract_minitest_failures(lines)
        blocks = []
        capturing = false

        lines.each do |line|
          stripped = line.strip
          if stripped == "Failure:" || stripped == "Error:"
            capturing = true
            blocks << line
          elsif capturing
            if stripped.start_with?("Finished in ") || stripped.match?(/ = [0-9.]+ s = [.FEKS]\z/)
              capturing = false
            else
              blocks << line
              capturing = false if stripped.start_with?("bin/rails test ")
            end
          end
        end

        blocks
      end

      # Ferrum only searches PATH. Agent machines often have just the Chromium that
      # Playwright or Puppeteer downloaded, so point Ferrum at the newest of those.
      def downloaded_browser
        return if !RUBY_PLATFORM.include?("linux") || ENV["BROWSER_PATH"].to_s != "" || browser_on_path?

        cache = ENV.fetch("XDG_CACHE_HOME") { File.join(Dir.home, ".cache") }
        Dir.glob("{ms-playwright/chromium,puppeteer/chrome}*/**/{chrome,chrome-headless-shell,headless_shell}", base: cache)
          .map { |path| File.join(cache, path) }
          .select { |path| File.file?(path) && File.executable?(path) }
          .max_by { |path| path.scan(/\d+/).map(&:to_i) }
      end

      # The names Ferrum tries.
      def browser_on_path?
        names = %w[chrome google-chrome google-chrome-stable google-chrome-beta chromium chromium-browser google-chrome-unstable]
        ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).product(names).any? do |directory, name|
          File.executable?(File.join(directory, name))
        end
      end
  end
end
