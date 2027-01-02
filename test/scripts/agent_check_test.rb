require "test_helper"
require "open3"
require "tmpdir"
require "yaml"
require "shellwords"
require_relative "../../config/checks"

class AgentCheckTest < ActiveSupport::TestCase
  test "static checks report every failure, not only the first" do
    output, status, commands = run_check(args: %w[--group static], fail_command: "rubocop", references: "[gone](missing.md)")

    assert_not status.success?
    assert_match(/^FAIL Local references \(exit 1\)/, output)
    assert_match(/^FAIL Ruby lint \(exit 23\)/, output)
    assert_includes output, "missing local reference: missing.md"
    assert_match(/^PASS Brakeman/, output)
    assert_no_match(/^PASS static checks/, output)
    assert_equal %w[brakeman bundle check-frontend rubocop], commands.pluck("name").sort
  end

  test "deploys wait for the same checks pull requests run" do
    # YAML reads the bare "on" key as true.
    checks = YAML.load_file(Rails.root.join(".github/workflows/ci.yml")).fetch(true)
    assert_equal %w[pull_request workflow_call], checks.keys

    jobs = YAML.load_file(Rails.root.join(".github/workflows/cd.yml")).fetch("jobs")
    assert_equal "./.github/workflows/ci.yml", jobs.dig("checks", "uses")
    assert_includes jobs.dig("deploy", "needs"), "checks"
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
