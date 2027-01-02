require "digest"
require "fileutils"
require "timeout"
require "tmpdir"
require "uri"

module Checks
  class Run
    # Everything db:test:prepare reads. A change to any of these builds a new template.
    DATABASE_INPUTS = %w[.ruby-version Gemfile.lock config/**/*.{rb,yml} db/**/*.rb lib/tasks/**/*.rake].freeze

    attr_reader :root

    def initialize(repository)
      @repository = repository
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
        "DATABASE_URL" => "sqlite3:#{URI::DEFAULT_PARSER.escape(database_path)}",
        "RUBOCOP_CACHE_ROOT" => "#{cache}/rubocop",
        "BOOTSNAP_CACHE_DIR" => "#{cache}/bootsnap",
        "BUNDLE_USER_CACHE" => "#{cache}/bundler",
        "BUNDLER_AUDIT_DB" => "#{root}/ruby-advisory-db",
        "XDG_CACHE_HOME" => "#{cache}/xdg"
      )
    end

    def check(label, *command, quiet: false)
      log = log_path(label)
      puts "RUN  #{label}" unless quiet
      exit_code = report(label, run_in_group(command, log), log, quiet: quiet)
      exit exit_code unless exit_code.zero?
    end

    # For checks that share no state. Waits for all of them, so one run shows
    # every failure instead of only the first.
    def check_together(commands)
      running = {}
      commands.each do |label, *command|
        puts "RUN  #{label}"
        running[label] = spawn_in_group(command, log_path(label))
      end
      exit_codes = running.keys.map do |label|
        status = Process.wait2(running[label]).last if running[label]
        running.delete(label)
        report(label, status, log_path(label))
      end
      failure = exit_codes.find(&:nonzero?)
      exit failure if failure
    ensure
      running&.each_value { |pid| stop_group(pid) if pid }
    end

    # Building the schema boots Rails. Focused runs copy the last database built
    # from the same inputs instead; bin/agent-check always builds a fresh one.
    def prepare_database
      template = File.join(@repository, "tmp/agent-check/databases", "#{database_fingerprint}.sqlite3")
      return FileUtils.cp(template, database_path) if File.file?(template)

      yield
      save_database(template)
    end

    # Full suites start a worker and a Chrome per core, so two at once double the
    # memory and finish no sooner. Agents in every worktree take turns; the lock
    # goes with this process, however it ends. Focused runs never wait.
    def wait_for_suite_turn
      return if ENV["CI"] || ENV["KNOWABLE_SUITE_TURN"]

      path = File.join(Dir.home, ".cache/knowable/suite.lock")
      FileUtils.mkdir_p(File.dirname(path))
      @suite_lock = File.open(path, File::RDWR | File::CREAT)
      unless @suite_lock.flock(File::LOCK_EX | File::LOCK_NB)
        puts "WAIT Another full suite is running on this machine"
        @suite_lock.flock(File::LOCK_EX)
      end
      ENV["KNOWABLE_SUITE_TURN"] = "1"
    rescue SystemCallError => error
      warn "Suite lock unavailable, running without it: #{error.message}"
    end

    def failure_excerpt(log)
      lines = File.readlines(log).map(&:scrub)
      diagnostics = extract_minitest_failures(lines)
      return lines.last(20).join if diagnostics.empty?

      summary = lines.last(5).select { |line| line.match?(/\A(?:Finished in |\d+ runs, )/) }
      output = diagnostics + summary
      return output.join if output.size <= 80

      (output.first(75) + [ "... (#{output.size - 75} more diagnostic lines in #{log})\n" ] + summary).join
    end

    private
      def log_path(label)
        File.join(root, "logs", "#{label.downcase.gsub(/[^a-z0-9]+/, '-')}.log")
      end

      def report(label, status, log, quiet: false)
        if status&.success?
          puts "PASS #{label}" unless quiet
          return 0
        end

        exit_code = status&.exitstatus || (status&.termsig ? 128 + status.termsig : 1)
        warn "FAIL #{label} (exit #{exit_code}); #{log}"
        warn failure_excerpt(log)
        exit_code
      end

      def database_path
        File.join(root, "test.sqlite3")
      end

      def database_fingerprint
        files = Dir.glob(DATABASE_INPUTS, base: @repository).sort
        Digest::SHA256.hexdigest(files.map { |file| "#{file}\0#{Digest::SHA256.file(File.join(@repository, file))}\n" }.join)
      end

      # Renaming keeps concurrent runs from copying a half-written template. A
      # leftover -wal file means the main file is incomplete, so skip that one.
      def save_database(template)
        return if !File.file?(database_path) || File.exist?("#{database_path}-wal")

        FileUtils.mkdir_p(File.dirname(template))
        partial = "#{template}.#{Process.pid}"
        FileUtils.cp(database_path, partial)
        File.rename(partial, template)
      end

      # A check in its own process group can be stopped whole. Without this, a
      # timeout that kills the runner leaves its test workers running.
      def run_in_group(command, log)
        pid = spawn_in_group(command, log)
        Process.wait2(pid).last if pid
      rescue SignalException
        stop_group(pid) if pid
        raise
      end

      def spawn_in_group(command, log)
        Process.spawn(*command, out: log, err: [ :child, :out ], pgroup: true)
      rescue Errno::ENOENT, Errno::EACCES => error
        File.write(log, "#{error.message}\n")
        nil
      end

      def stop_group(pid)
        Process.kill(:TERM, -pid)
        Timeout.timeout(5) { Process.wait(pid) }
      rescue Timeout::Error
        Process.kill(:KILL, -pid)
      rescue Errno::ESRCH, Errno::ECHILD
        nil
      end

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
