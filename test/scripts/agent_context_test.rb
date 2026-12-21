require "test_helper"
require "fileutils"
require "open3"
require "tmpdir"
require "yaml"
require_relative "../../lib/checks/agent_context"

class AgentContextTest < ActiveSupport::TestCase
  test "current agent-facing documents are classified and within budget" do
    assert_empty Checks::AgentContext.new(Rails.root).check
  end

  test "agent map validates every surface path and filters by change area" do
    map = Rails.root.join("bin/agent-map").to_s
    stdout, stderr, status = Open3.capture3(RbConfig.ruby, map, "--check")
    assert status.success?, stdout + stderr

    stdout, stderr, status = Open3.capture3(RbConfig.ruby, map, "calendar")
    assert status.success?, stdout + stderr
    assert_includes stdout, "Calendar, add event, class meetings"
    assert_not_includes stdout, "Saved summaries"
  end

  test "an over-budget document fails instead of silently growing context" do
    with_repo do |root|
      write(root, "AGENTS.md", "x" * 101)
      write_manifest(root, "AGENTS.md" => { "role" => "instruction", "budget" => 100 })

      assert_includes Checks::AgentContext.new(root).check,
        "AGENTS.md: 101 bytes exceeds 100-byte budget"
    end
  end

  test "an unclassified markdown file fails" do
    with_repo do |root|
      write(root, "docs/new-guidance.md", "Read this.")
      write_manifest(root)

      assert_includes Checks::AgentContext.new(root).check,
        "docs/new-guidance.md: unclassified agent-facing document (add it to config/agent_context.yml)"
    end
  end

  test "a surface map path that no longer exists fails" do
    with_repo do |root|
      write_manifest(root)
      write(root, "config/surfaces.yml", {
        "surfaces" => [ { "change" => "Moved surface", "start" => [ %w[view app/views/missing.html.erb] ] } ]
      }.to_yaml)

      assert_includes Checks::AgentContext.new(root).check,
        "config/surfaces.yml: Moved surface: missing view: app/views/missing.html.erb"
    end
  end

  private
    def with_repo
      Dir.mktmpdir("agent-context") { |root| yield root }
    end

    def write(root, path, content)
      file = File.join(root, path)
      FileUtils.mkdir_p(File.dirname(file))
      File.write(file, content)
    end

    def write_manifest(root, documents = {})
      write(root, "config/agent_context.yml", { "documents" => documents }.to_yaml)
      write(root, "config/surfaces.yml", { "surfaces" => [] }.to_yaml)
    end
end
