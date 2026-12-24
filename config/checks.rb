# Shared by bin/agent-check, bin/ci, and the GitHub Actions jobs.
module Checks
  GROUPS = %w[static test].freeze

  BROWSER_PROBE = <<~'RUBY'
    require "ferrum"
    begin
      browser = Ferrum::Browser.new(timeout: 30, process_timeout: 30, browser_options: { "no-sandbox" => nil, "disable-dev-shm-usage" => nil })
      abort "Browser cannot execute JavaScript" unless browser.evaluate("1 + 1") == 2
    rescue StandardError => error
      warn "Chrome/Chromium must be installed and allowed to launch. Set BROWSER_PATH if needed."
      warn "#{error.class}: #{error.message}"
      exit 1
    ensure
      browser&.quit
    end
  RUBY

  def self.parse_shard(value)
    match = /\A(\d+)\/(\d+)\z/.match(value.to_s)
    raise ArgumentError, "Invalid shard: #{value} (expected INDEX/TOTAL)" unless match

    index = match[1].to_i
    total = match[2].to_i
    raise ArgumentError, "Invalid shard: #{value} (INDEX must be between 1 and TOTAL)" unless total >= 1 && index.between?(1, total)

    [ index, total ]
  end

  def self.test_files(shard: nil)
    files = Dir.glob("test/**/*_test.rb").reject { |file| file.start_with?("test/system/") }.sort
    return files unless shard

    index, total = shard
    files.each_with_index.filter_map { |file, position| file if position % total == index - 1 }
  end

  def self.commands(group: nil, shard: nil)
    raise ArgumentError, "Unknown check group: #{group}" if group && !GROUPS.include?(group)
    raise ArgumentError, "--shard is only supported with --group test" if shard && group != "test"

    run_browser_probe = shard.nil? || shard.first == 1
    run_js_and_seeds = shard.nil? || (shard.last == 1 ? shard.first == 1 : shard.first == 2)
    rails_test_command = if shard
      files = test_files(shard: shard)
      raise ArgumentError, "Shard #{shard.join('/')} matched no Rails test files" if files.empty?

      [ "test", "Rails tests", "bin/rails", "test", "--verbose", *files ]
    else
      [ "test", "Rails tests", "bin/rails", "test", "--verbose" ]
    end

    checks = [
      [ "static", "Local references", RbConfig.ruby, "bin/check-local-references" ],
      [ "static", "Agent context", RbConfig.ruby, "bin/check-agent-context" ],
      [ nil, "Bundle prerequisites", "bundle", "check" ]
    ]
    checks << [ "test", "Node prerequisite", "node", "--version" ] if run_js_and_seeds
    checks << [ "test", "Browser prerequisite", "bundle", "exec", "ruby", "-e", BROWSER_PROBE ] if run_browser_probe
    checks.concat([
      [ "static", "Ruby lint", "bin/rubocop" ],
      [ "static", "Frontend structure and CSS", RbConfig.ruby, "bin/check-frontend" ],
      [ "static", "Brakeman", "bin/brakeman", "--quiet", "--no-pager", "--exit-on-warn", "--exit-on-error" ],
      # Last, because a new advisory can fail these without any change here.
      [ "static", "Importmap audit", "bin/importmap", "audit" ],
      [ "static", "Gem audit", "bin/bundler-audit" ],
      [ "test", "Test database", "bin/rails", "db:test:prepare" ],
      rails_test_command
    ])
    if run_js_and_seeds
      Dir.glob("test/javascript/*_test.mjs").sort.each do |file|
        checks << [ "test", "JavaScript #{File.basename(file, '.mjs')}", "node", file ]
      end
      checks << [ "test", "Seeds", "bin/rails", "db:seed:replant" ]
    end

    checks.select { |check_group, *| group.nil? || check_group.nil? || check_group == group }
      .map { |_, *command| command }
  end
end
