require "digest"
require "fileutils"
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

    # Building the schema boots Rails. Focused runs copy the last database built
    # from the same inputs instead; bin/agent-check always builds a fresh one.
    def prepare_database
      template = File.join(@repository, "tmp/agent-check/databases", "#{database_fingerprint}.sqlite3")
      return FileUtils.cp(template, database_path) if File.file?(template)

      yield
      save_database(template)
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
