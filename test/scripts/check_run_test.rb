require "test_helper"
require "open3"
require "tmpdir"

class CheckRunTest < ActiveSupport::TestCase
  test "full and focused runs can write concurrently without sharing databases storage or logs" do
    Dir.mktmpdir("concurrent-checks") do |root|
      prepare_repository(root)
      env = {
        "PATH" => "#{root}/bin:#{ENV.fetch('PATH')}",
        "CHECK_BARRIER" => "#{root}/barrier",
        "DATABASE_URL" => "sqlite3:#{root}/must-not-use.sqlite3",
        "KNOWABLE_TEST_RUN_ROOT" => "#{root}/must-not-use"
      }
      FileUtils.mkdir_p(env.fetch("CHECK_BARRIER"))
      commands = [ [ "bin/agent-check", "--group", "test" ], [ "bin/test", "test/models/example_test.rb:12" ] ]
      results = commands.map do |command|
        Thread.new { Open3.capture3(env, RbConfig.ruby, *command, chdir: root) }
      end.map(&:value)
      results.each do |stdout, stderr, status|
        assert status.success?, stdout + stderr
        assert_match(/PASS .*; logs: .*\/runs\/run-.*\/logs/, stdout)
      end

      runs = Dir.glob("#{root}/tmp/agent-check/runs/*")
      assert_equal 2, runs.size
      receipts = runs.map { |run| JSON.parse(File.read("#{run}/receipt.json")) }
      assert_equal 2, receipts.map { |receipt| receipt.fetch("database") }.uniq.size
      runs.each do |run|
        assert File.file?("#{run}/test.sqlite3")
        assert File.file?("#{run}/storage/upload.txt")
        assert File.file?("#{run}/logs/rails-tests.log")
        assert_equal "one writer\n", File.read("#{run}/logs/rails.log")
      end
      assert_includes receipts.map { |receipt| receipt.fetch("args") }, [ "test", "test/models/example_test.rb:12" ]
      assert_not File.exist?("#{root}/must-not-use.sqlite3")
    end
  end

  test "focused failures preserve their status and retain the failed command log" do
    Dir.mktmpdir("focused-check") do |root|
      prepare_repository(root)
      stdout, stderr, status = Open3.capture3({ "CHECK_FAIL" => "1" }, RbConfig.ruby,
        "bin/test", "test/models/example_test.rb", chdir: root)

      assert_equal 23, status.exitstatus
      assert_includes stderr, "FAIL Rails tests (exit 23)"
      assert_includes stderr, "deliberate test failure"
      assert_not_includes stdout, "PASS Rails tests"
      assert_equal 1, Dir.glob("#{root}/tmp/agent-check/runs/*/logs/rails-tests.log").size
    end
  end

  test "bin/runner prepares an isolated database and streams runner output" do
    Dir.mktmpdir("runner-check") do |root|
      prepare_repository(root)
      env = {
        "PATH" => "#{root}/bin:#{ENV.fetch('PATH')}",
        "DATABASE_URL" => "sqlite3:#{root}/must-not-use.sqlite3"
      }
      stdout, stderr, status = Open3.capture3(env, RbConfig.ruby, "bin/runner", "puts :ok", chdir: root)

      assert status.success?, stdout + stderr
      assert_equal "runner:puts :ok\n", stdout
      assert_not File.exist?("#{root}/must-not-use.sqlite3")
      assert_equal 1, Dir.glob("#{root}/tmp/agent-check/runs/*/test.sqlite3").size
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
end
