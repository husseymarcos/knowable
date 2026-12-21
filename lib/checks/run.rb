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
  end
end
