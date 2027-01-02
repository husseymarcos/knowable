# Shared by bin/agent-check, bin/ci, and the GitHub Actions jobs.
module Checks
  GROUPS = %w[static test].freeze

  def self.parse_shard(value)
    match = /\A(\d+)\/(\d+)\z/.match(value.to_s)
    raise ArgumentError, "Invalid shard: #{value} (expected INDEX/TOTAL)" unless match

    index = match[1].to_i
    total = match[2].to_i
    raise ArgumentError, "Invalid shard: #{value} (INDEX must be between 1 and TOTAL)" unless total >= 1 && index.between?(1, total)

    [ index, total ]
  end

  def self.test_files(shard:)
    files = Dir.glob("test/**/*_test.rb").sort

    index, total = shard
    buckets = Array.new(total) { [] }
    weights = Array.new(total, 0)
    # Shard 2 also runs JS tests and db:seed:replant; bias it slightly lighter.
    weights[1] += 25_000 if total >= 2

    files.sort_by { |file| [ -File.size(file), file ] }.each do |file|
      target = weights.each_with_index.min_by { |weight, i| [ weight, i ] }.last
      buckets[target] << file
      weights[target] += File.size(file)
    end

    buckets[index - 1].sort
  end

  def self.commands(group: nil, shard: nil)
    raise ArgumentError, "Unknown check group: #{group}" if group && !GROUPS.include?(group)
    raise ArgumentError, "--shard is only supported with --group test" if shard && group != "test"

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
      [ "static", "Test shards", RbConfig.ruby, "bin/check-test-shards" ],
      [ nil, "Bundle prerequisites", "bundle", "check" ]
    ]
    checks << [ "test", "Node prerequisite", "node", "--version" ] if run_js_and_seeds
    checks << [ "test", "PDF/Image system prerequisites", RbConfig.ruby, "-rbundler/setup", "-e",
      'missing = []; missing << "poppler-utils (pdftotext)" unless system("which", "pdftotext", out: File::NULL, err: File::NULL); begin; require "vips"; Vips.version(0); rescue LoadError, StandardError; missing << "libvips"; end; unless missing.empty?; warn "Missing system prerequisites: #{missing.join(", ")} (install libvips42 and poppler-utils)"; exit 1; end' ]
    checks.concat([
      [ "static", "Ruby lint", "bin/rubocop" ],
      [ "static", "Frontend structure and CSS", RbConfig.ruby, "bin/check-frontend" ],
      [ "static", "Brakeman", "bin/brakeman", "--quiet", "--no-pager", "--exit-on-warn", "--exit-on-error" ],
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
