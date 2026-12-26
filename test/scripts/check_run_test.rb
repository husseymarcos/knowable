require "test_helper"
require "open3"
require "tmpdir"

class CheckRunTest < ActiveSupport::TestCase
  test "full suites take turns while focused runs start at once" do
    Dir.mktmpdir("suite-turns") do |root|
      prepare_repository(root)
      FileUtils.mkdir_p([ "#{root}/barrier", "#{root}/.cache/knowable" ])
      # One file already in the barrier lets a single fake suite pass it.
      File.write("#{root}/barrier/peer", "ready")
      env = { "PATH" => "#{root}/bin:#{ENV.fetch('PATH')}", "CHECK_BARRIER" => "#{root}/barrier",
        "HOME" => root, "CI" => nil, "KNOWABLE_SUITE_TURN" => nil }

      File.open("#{root}/.cache/knowable/suite.lock", File::RDWR | File::CREAT) do |held|
        held.flock(File::LOCK_EX)
        _, _, focused = Open3.capture3(env, RbConfig.ruby, "bin/test", "test/models/example_test.rb", chdir: root)
        assert focused.success?
        FileUtils.rm(Dir.glob("#{root}/barrier/run-*"))

        Open3.popen2e(env, RbConfig.ruby, "bin/test", chdir: root) do |_, output, full|
          assert_match(/\AWAIT /, output.gets)
          assert_empty Dir.glob("#{root}/barrier/run-*")
          held.flock(File::LOCK_UN)
          assert_includes output.read, "PASS Rails tests"
          assert full.value.success?
        end
      end
    end
  end

  test "focused runs reuse the prepared database until its inputs change" do
    Dir.mktmpdir("reused-database") do |root|
      prepare_repository(root)
      FileUtils.mkdir_p("#{root}/db")
      File.write("#{root}/db/schema.rb", "version 1")

      first, second = Array.new(2) { run_probe_insert(root) }
      assert_equal [ true, false ], [ first, second ].map { |run| File.exist?("#{run}/prepared") }
      # Each run writes one row to its own copy, so the second must not see the first's.
      assert_equal [ 1, 1 ], [ first, second ].map { |run| probe_count(run) }

      File.write("#{root}/db/schema.rb", "version 2")
      assert File.exist?("#{run_probe_insert(root)}/prepared")
    end
  end

  test "a failed database preparation is never reused" do
    Dir.mktmpdir("failed-database") do |root|
      prepare_repository(root)
      2.times do
        _, stderr, status = Open3.capture3({ "CHECK_FAIL_PREPARE" => "1" }, RbConfig.ruby, "bin/runner", "insert", chdir: root)
        assert_equal 24, status.exitstatus
        assert_includes stderr, "FAIL Test database (exit 24)"
      end
      assert_empty Dir.glob("#{root}/tmp/agent-check/databases/*")
    end
  end

  test "a downloaded Chromium is used only when no browser is configured or installed" do
    skip "Ferrum finds installed browsers itself outside Linux" unless RUBY_PLATFORM.include?("linux")

    Dir.mktmpdir("browser") do |root|
      cache = "#{root}/cache"
      downloads = %w[999 1260].map { |version| "#{cache}/ms-playwright/chromium_headless_shell-#{version}/linux64/chrome-headless-shell" }
      [ *downloads, "#{root}/installed/chromium" ].each { |path| write_executable(path) }

      assert_equal downloads.last, browser_path(root, "XDG_CACHE_HOME" => cache)
      assert_equal "/custom/chrome", browser_path(root, "XDG_CACHE_HOME" => cache, "BROWSER_PATH" => "/custom/chrome")
      assert_equal "", browser_path(root, "XDG_CACHE_HOME" => cache, "PATH" => "#{root}/installed")
      assert_equal "", browser_path(root, "XDG_CACHE_HOME" => "#{root}/empty")
    end
  end

  private
    def run_probe_insert(root)
      before = Dir.glob("#{root}/tmp/agent-check/runs/*")
      stdout, stderr, status = Open3.capture3(RbConfig.ruby, "bin/runner", "insert", chdir: root)
      assert status.success?, stdout + stderr
      (Dir.glob("#{root}/tmp/agent-check/runs/*") - before).sole
    end

    def probe_count(run)
      database = SQLite3::Database.new("#{run}/test.sqlite3")
      database.get_first_value("SELECT COUNT(*) FROM probes")
    ensure
      database&.close
    end

    # A stopped process can linger as a zombie until its new parent reaps it.
    def running?(pid)
      state = `ps -o stat= -p #{pid}`.strip
      state.present? && !state.start_with?("Z")
    end

    def prepare_repository(root)
      %w[bin config lib/checks test/javascript].each { |directory| FileUtils.mkdir_p("#{root}/#{directory}") }
      %w[bin/test bin/runner bin/agent-check config/checks.rb lib/checks/run.rb].each do |file|
        FileUtils.cp(Rails.root.join(file), "#{root}/#{file}")
      end
      File.write("#{root}/bin/rails", <<~'RUBY')
        #!/usr/bin/env ruby
        require "json"
        require "fileutils"
        require "sqlite3"
        require "uri"
        require "timeout"
        root = ENV.fetch("KNOWABLE_TEST_RUN_ROOT")
        path = URI::DEFAULT_PARSER.unescape(ENV.fetch("DATABASE_URL").delete_prefix("sqlite3:"))
        database = SQLite3::Database.new(path)
        database.busy_timeout = 100
        if ARGV.first == "db:test:prepare"
          exit 24 if ENV["CHECK_FAIL_PREPARE"]
          database.execute("CREATE TABLE probes (value TEXT)")
          File.write("#{root}/prepared", "")
        elsif ARGV.first == "runner"
          database.execute("INSERT INTO probes VALUES ('runner')") if ARGV[1] == "insert"
          puts "runner:#{ARGV.drop(1).join(' ')}"
        elsif ARGV.first == "test"
          if ENV["CHECK_FAIL"]
            warn "deliberate test failure"
            exit 23
          end
          database.transaction do
            database.execute("INSERT INTO probes VALUES ('one writer')")
            barrier = ENV.fetch("CHECK_BARRIER")
            File.write(File.join(barrier, File.basename(root)), "ready")
            Timeout.timeout(10) { sleep 0.01 until Dir.children(barrier).size == 2 }
          end
          FileUtils.mkdir_p("#{root}/storage")
          File.write("#{root}/storage/upload.txt", "isolated upload")
          File.write("#{root}/logs/rails.log", "one writer\n")
          File.write("#{root}/receipt.json", JSON.generate(database: path, args: ARGV))
        end
        database.close
      RUBY
      File.chmod(0o755, "#{root}/bin/rails")
      %w[bundle node].each do |name|
        File.write("#{root}/bin/#{name}", "#!/usr/bin/env ruby\nexit 0\n")
        File.chmod(0o755, "#{root}/bin/#{name}")
      end
    end

    def write_executable(path)
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, "")
      File.chmod(0o755, path)
    end

    def browser_path(root, env)
      script = "require ARGV.first; Checks::Run.new(ARGV.last); print ENV['BROWSER_PATH']"
      defaults = { "BROWSER_PATH" => nil, "PATH" => "#{root}/no-browser", "RUBYOPT" => nil }
      output, status = Open3.capture2e(defaults.merge(env), RbConfig.ruby, "-e", script, Rails.root.join("lib/checks/run.rb").to_s, root)
      assert status.success?, output
      output
    end
end
