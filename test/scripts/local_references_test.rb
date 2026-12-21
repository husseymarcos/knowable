require "test_helper"
require "open3"
require "tmpdir"

class LocalReferencesTest < ActiveSupport::TestCase
  test "resolves local files and directories beside the document from another working directory" do
    output, status = check_references(<<~MARKDOWN)
      Read [context](CONTEXT.md#language) and `CONTEXT.md`.
      Use `icons/` and [sources](icons/sources.json).
      See [website](https://example.com/missing), [email](mailto:hello@example.com),
      [section](#language), and [host](//example.com/missing).
      Example command: `bin/rubocop app/models/example.rb`.
    MARKDOWN

    assert status.success?, output
    assert_includes output, "PASS Local references"
  end

  test "reports every missing link and literal path with its line number" do
    output, status = check_references(<<~MARKDOWN)
      Read `docs/agents/domain.md` and [ADRs](docs/adr/).
      See [tracker](docs/agents/issue-tracker.md#usage).
    MARKDOWN

    assert_equal 1, status.exitstatus
    assert_includes output, "AGENTS.md:1: missing local reference: docs/agents/domain.md"
    assert_includes output, "AGENTS.md:1: missing local reference: docs/adr/"
    assert_includes output, "AGENTS.md:2: missing local reference: docs/agents/issue-tracker.md#usage"
    assert_not_includes output, "PASS Local references"
  end

  private
    def check_references(content)
      Dir.mktmpdir("local-references") do |root|
        FileUtils.mkdir_p("#{root}/icons")
        File.write("#{root}/CONTEXT.md", "# Context\n")
        File.write("#{root}/icons/sources.json", "{}")
        File.write("#{root}/AGENTS.md", content)
        stdout, stderr, status = Open3.capture3(RbConfig.ruby,
          Rails.root.join("bin/check-local-references").to_s, "#{root}/AGENTS.md", chdir: Dir.tmpdir)
        [ stdout + stderr, status ]
      end
    end
end
