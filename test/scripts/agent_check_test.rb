require "test_helper"
require "open3"
require "tmpdir"
require "yaml"
require "shellwords"
require_relative "../../config/checks"

class AgentCheckTest < ActiveSupport::TestCase
  test "missing local references stop before prerequisites" do
    output, status, commands = run_check(references: "Read `docs/agents/domain.md`.\n")

    assert_equal 1, status.exitstatus
    assert_includes output, "FAIL Local references"
    assert_includes output, "AGENTS.md:1: missing local reference: docs/agents/domain.md"
    assert_empty commands
  end

  test "failed lint stops before later successful checks and preserves its exit status" do
    output, status, commands = run_check(fail_command: "rubocop")

    assert_equal 23, status.exitstatus
    assert_match(/FAIL Ruby lint \(exit 23\)/, output)
    assert_equal "rubocop", commands.last.fetch("name")
    assert_not commands.any? { |command| command.fetch("name") == "rails" }
    assert_not_includes output, "PASS All agent checks"
  end

  test "failure_excerpt surfaces buried Minitest errors ahead of verbose passing output" do
    Dir.mktmpdir("excerpt") do |dir|
      run = Checks::Run.new(dir)
      log = File.join(run.root, "logs", "rails-tests.log")
      passing_tail = (1..30).map { |i| "PassingTest#test_case_#{i} = 0.01 s = .\n" }.join
      File.write(log, <<~LOG)
        Error:
        SummaryTest#test_incomplete:
        NameError: uninitialized constant Summary::HtmlDocument::InvalidContent
            test/models/summary_test.rb:312:in 'block in <class:SummaryTest>'

        bin/rails test test/models/summary_test.rb:308

        #{passing_tail}
        Finished in 12.34s, 10.0 runs/s, 50.0 assertions/s.
        539 runs, 4760 assertions, 0 failures, 1 errors, 0 skips
      LOG

      excerpt = run.failure_excerpt(log)
      assert_includes excerpt, "SummaryTest#test_incomplete:"
      assert_includes excerpt, "bin/rails test test/models/summary_test.rb:308"
      assert_includes excerpt, "539 runs, 4760 assertions, 0 failures, 1 errors, 0 skips"
      assert_not_includes excerpt, "PassingTest#test_case_25"
    end
  end

  test "deploys wait for the same checks pull requests run" do
    # YAML reads the bare "on" key as true.
    checks = YAML.load_file(Rails.root.join(".github/workflows/ci.yml")).fetch(true)
    assert_equal %w[pull_request workflow_call], checks.keys

    jobs = YAML.load_file(Rails.root.join(".github/workflows/deploy.yml")).fetch("jobs")
    assert_equal "./.github/workflows/ci.yml", jobs.dig("checks", "uses")
    assert_equal "checks", jobs.dig("deploy", "needs")
  end

  test "GitHub jobs execute exactly the same checks as the complete local runner" do
    workflow = YAML.load_file(Rails.root.join(".github/workflows/ci.yml"))
    local_checks = Checks.commands
    github_checks = workflow.fetch("jobs").flat_map do |name, job|
      runners = job.fetch("steps").filter_map { |step| step["run"] if step["run"]&.start_with?("bin/agent-check") }
      assert_equal 1, runners.size, "Expected one bin/agent-check step in #{name}"
      shards = job.dig("strategy", "matrix", "shard") || [ nil ]
      shards.flat_map do |shard_index|
        expanded = shard_index ? runners.fetch(0).gsub("${{ matrix.shard }}", shard_index.to_s) : runners.fetch(0)
        tokens = Shellwords.split(expanded)
        assert_equal "bin/agent-check", tokens[0]
        assert_equal [ "--group", name ], tokens[1, 2]
        shard = tokens[3] == "--shard" ? Checks.parse_shard(tokens[4]) : nil
        Checks.commands(group: name, shard: shard)
      end
    end

    local_rails, local_other = local_checks.partition { |label, *| label == "Rails tests" }
    github_rails, github_other = github_checks.partition { |label, *| label == "Rails tests" }

    # Each isolated GitHub job checks its own bundle installation.
    assert_equal local_other.sort, github_other.uniq.sort
    assert_equal 1, local_rails.size
    sharded_files = github_rails.flat_map { |_, *command| command.drop(3) }
    assert_equal Checks.test_files, sharded_files.sort
    assert_equal sharded_files.uniq.size, sharded_files.size, "Sharded test files must not overlap"

    output, status, commands = run_check(args: [ "--group", "scan_js" ])
    assert status.success?, output
    assert_equal [ [ "bundle", [ "check" ] ], [ "importmap", [ "audit" ] ] ],
      commands.map { |command| [ command.fetch("name"), command.fetch("args") ] }
  end

  test "unknown groups fail instead of silently passing an empty suite" do
    output, status, commands = run_check(args: [ "--group", "missing" ])

    assert_equal 1, status.exitstatus
    assert_includes output, "invalid argument"
    assert_empty commands
  end

  test "sharded test runs partition Rails test files and spread browser probe, JS, and seeds across shards" do
    test_files = %w[test/models/a_test.rb test/models/b_test.rb test/models/c_test.rb]
    output1, status1, commands1 = run_check(args: [ "--group", "test", "--shard", "1/2" ], test_files: test_files)
    output2, status2, commands2 = run_check(args: [ "--group", "test", "--shard", "2/2" ], test_files: test_files)

    assert status1.success?, output1
    assert status2.success?, output2

    rails1 = commands1.find { |command| command.fetch("name") == "rails" && command.fetch("args").first == "test" }.fetch("args")
    rails2 = commands2.find { |command| command.fetch("name") == "rails" && command.fetch("args").first == "test" }.fetch("args")
    assert_equal [ "test", "--verbose", "test/models/a_test.rb", "test/models/c_test.rb" ], rails1
    assert_equal [ "test", "--verbose", "test/models/b_test.rb" ], rails2

    assert commands1.any? { |command| command.fetch("name") == "bundle" && command.fetch("args").first == "exec" }
    assert_not commands1.any? { |command| command.fetch("name") == "node" }
    assert_not commands1.any? { |command| command.fetch("args").include?("db:seed:replant") }
    assert_not commands2.any? { |command| command.fetch("name") == "bundle" && command.fetch("args").first == "exec" }
    assert commands2.any? { |command| command.fetch("name") == "node" }
    assert commands2.any? { |command| command.fetch("args").include?("db:seed:replant") }
  end

  test "invalid shard arguments fail without running commands" do
    output, status, commands = run_check(args: [ "--group", "test", "--shard", "3/2" ])

    assert_equal 1, status.exitstatus
    assert_includes output, "Invalid shard"
    assert_empty commands
  end

  test "successful validation runs every check with writable caches and preserves parallel worker settings" do
    output, status, commands = run_check

    assert status.success?, output
    assert_includes output, "PASS All agent checks"
    assert_equal %w[bundle node bundle rubocop check-frontend bundler-audit importmap brakeman rails rails node rails], commands.map { |command| command.fetch("name") }
    assert_equal [ "--quiet", "--no-pager", "--exit-on-warn", "--exit-on-error" ], commands.find { |command| command.fetch("name") == "brakeman" }.fetch("args")
    assert_equal [ [ "db:test:prepare" ], [ "test", "--verbose" ], [ "db:seed:replant" ] ],
      commands.select { |command| command.fetch("name") == "rails" }.map { |command| command.fetch("args") }
    assert_equal [ [ "--version" ], [ "test/javascript/example_test.mjs" ] ],
      commands.select { |command| command.fetch("name") == "node" }.map { |command| command.fetch("args") }
    commands.each do |command|
      assert_equal "test", command.fetch("rails_env")
      assert_equal "8", command.fetch("workers")
      assert command.fetch("caches_writable")
    end
  end

  private
    def run_check(fail_command: "", references: "", reference_document: "AGENTS.md", args: [], javascript_files: %w[example_test.mjs], test_files: [])
      Dir.mktmpdir("agent-check") do |root|
        FileUtils.mkdir_p([ "#{root}/bin", "#{root}/config", "#{root}/lib/checks", "#{root}/test/javascript", "#{root}/app/assets/stylesheets" ])
        FileUtils.cp(Rails.root.join("bin/agent-check"), "#{root}/bin/agent-check")
        FileUtils.cp(Rails.root.join("lib/checks/run.rb"), "#{root}/lib/checks/run.rb")
        FileUtils.cp(Rails.root.join("config/checks.rb"), "#{root}/config/checks.rb")
        FileUtils.cp(Rails.root.join("bin/check-local-references"), "#{root}/bin/check-local-references")
        FileUtils.cp(Rails.root.join("bin/check-agent-context"), "#{root}/bin/check-agent-context")
        FileUtils.cp(Rails.root.join("lib/checks/agent_context.rb"), "#{root}/lib/checks/agent_context.rb")
        FileUtils.cp(Rails.root.join("config/agent_context.yml"), "#{root}/config/agent_context.yml")
        FileUtils.cp(Rails.root.join("config/surfaces.yml"), "#{root}/config/surfaces.yml")
        FileUtils.cp_r(Rails.root.join("config/skills"), "#{root}/config/skills")
        File.write("#{root}/AGENTS.md", "")
        %w[
          ARCHITECTURE.md CONTEXT.md README.md PRODUCT.md DESIGN.md
          test/README.md test/fixtures/files/README.md app/assets/stylesheets/README.md
          app/assets/images/brands/README.md
        ].each do |path|
          FileUtils.mkdir_p(File.dirname("#{root}/#{path}"))
          File.write("#{root}/#{path}", "")
        end
        YAML.load_file(Rails.root.join("config/surfaces.yml")).fetch("surfaces").each do |surface|
          (surface.fetch("start", []) + surface.fetch("browser", [])).each do |_label, path|
            FileUtils.mkdir_p(File.join(root, path))
          end
        end
        File.write("#{root}/#{reference_document}", references)
        javascript_files.each { |file| File.write("#{root}/test/javascript/#{file}", "") }
        test_files.each do |file|
          FileUtils.mkdir_p(File.dirname("#{root}/#{file}"))
          File.write("#{root}/#{file}", "")
        end
        fake_command = <<~'SH'
          #!/bin/sh
          name=${0##*/}
          writable=true
          for var in RUBOCOP_CACHE_ROOT BOOTSNAP_CACHE_DIR BUNDLE_USER_CACHE XDG_CACHE_HOME; do
            eval "dir=\$$var"
            [ -w "$dir" ] || writable=false
          done
          [ -w "${BUNDLER_AUDIT_DB%/*}" ] || writable=false
          {
            printf '%s\0%s\0%s\0%s\0' "$name" "$RAILS_ENV" "$PARALLEL_WORKERS" "$writable"
            for arg in "$@"; do
              printf '%s\0' "$arg"
            done
            printf '__END__\0'
          } >> "$CHECK_COMMAND_LOG"
          if [ "$name" = "$CHECK_FAIL_COMMAND" ] || [ "$name $1" = "$CHECK_FAIL_COMMAND" ]; then
            echo "Simulated command failure"
            exit 23
          fi
          echo "Simulated command success"
        SH
        %w[bundle node rubocop bundler-audit importmap brakeman rails].each do |name|
          File.write("#{root}/bin/#{name}", fake_command)
          File.chmod(0o755, "#{root}/bin/#{name}")
        end
        File.write("#{root}/bin/check-frontend", <<~'RUBY')
          #!/usr/bin/env ruby
          caches = %w[RUBOCOP_CACHE_ROOT BOOTSNAP_CACHE_DIR BUNDLE_USER_CACHE XDG_CACHE_HOME]
          writable = caches.all? { |key| File.writable?(ENV.fetch(key)) } && File.writable?(File.dirname(ENV.fetch("BUNDLER_AUDIT_DB")))
          fields = [ "check-frontend", ENV["RAILS_ENV"], ENV["PARALLEL_WORKERS"], writable.to_s, *ARGV, "__END__" ]
          File.open(ENV.fetch("CHECK_COMMAND_LOG"), "ab") { |file| file.write("#{fields.join("\0")}\0") }
          failed = [ "check-frontend", "check-frontend #{ARGV.first}" ].include?(ENV["CHECK_FAIL_COMMAND"])
          puts(failed ? "Simulated command failure" : "Simulated command success")
          exit(failed ? 23 : 0)
        RUBY
        File.chmod(0o755, "#{root}/bin/check-frontend")
        command_log = "#{root}/commands.log"
        env = { "PATH" => "#{root}/bin:#{ENV.fetch('PATH')}", "CHECK_COMMAND_LOG" => command_log, "CHECK_FAIL_COMMAND" => fail_command,
          "RAILS_ENV" => "production", "PARALLEL_WORKERS" => "8", "RUBOCOP_CACHE_ROOT" => "/unwritable", "RUBYOPT" => nil }
        stdout, stderr, status = Open3.capture3(env, RbConfig.ruby, "#{root}/bin/agent-check", *args, chdir: Dir.tmpdir)
        commands = parse_command_log(command_log)
        [ stdout + stderr, status, commands ]
      end
    end

    def parse_command_log(path)
      return [] unless File.exist?(path)

      File.binread(path).split("__END__\0").map do |record|
        name, rails_env, workers, writable, *args = record.split("\0", -1)
        args.pop if args.last == ""
        { "name" => name, "args" => args, "rails_env" => rails_env, "workers" => workers, "caches_writable" => writable == "true" }
      end
    end
end
