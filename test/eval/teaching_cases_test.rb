require "test_helper"
require_relative "../../eval/teaching/support"
require_relative "../../eval/teaching/checks"

# Offline gate for eval/teaching: every case must be complete, its fixture
# must contain the markers it claims to test, and its inputs must drive the
# real Ai::Teaching prompts with the declared language wiring. Live model
# quality is scored separately (bin/runner eval/teaching/run.rb) and is
# never asserted here — these tests make no API calls.
class TeachingCasesTest < ActiveSupport::TestCase
  ALLOWED_COVERS = %w[
    bilingual retain-language messy-sources stem exercises-transfer
    nova-explain nova-revise feedback
  ].freeze
  REQUIRED_KEYS = %w[
    id title task course_language subject difficulty covers source_name
    source_file prompt_file expect_file markers checks
  ].freeze

  test "every teaching eval case is complete and self-consistent" do
    cases = TeachingEval.cases
    assert_operator cases.size, :>=, 10, "teaching eval suite shrank unexpectedly"
    assert_equal cases.map(&:id).uniq, cases.map(&:id), "duplicate case ids"

    cases.each do |entry|
      assert_equal entry.id, File.basename(entry.dir), "#{entry.id}: directory name must match id"
      REQUIRED_KEYS.each do |key|
        assert entry.data.key?(key), "#{entry.id}: case.yaml missing #{key}"
      end
      assert_includes Ai::Teaching::CONTRACTS.keys, entry.task, "#{entry.id}: unknown task"
      assert_includes Course::LANGUAGES.values, entry.language, "#{entry.id}: unknown language"
      assert_includes %w[medium hard], entry["difficulty"], "#{entry.id}: unknown difficulty"
      assert_operator entry["covers"]&.size.to_i, :>=, 1, "#{entry.id}: covers is empty"
      assert_equal [], Array(entry["covers"]) - ALLOWED_COVERS, "#{entry.id}: unknown covers tags"
      assert_equal [], Array(entry["checks"]) - TeachingEval::Checks::NAMES, "#{entry.id}: unknown checks"

      assert entry.source_text.strip.present?, "#{entry.id}: source fixture is blank"
      assert entry.prompt_text.strip.present?, "#{entry.id}: prompt fixture is blank"
      assert_includes entry.expect_text, "## Must", "#{entry.id}: expect.md has no rubric"
      assert_includes entry.source_text, "Source: #{entry.source_name}", "#{entry.id}: source misses its Source header"

      combined = "#{entry.source_text}\n#{entry.prompt_text}"
      Array(entry["markers"]).each do |marker|
        assert_includes combined, marker, "#{entry.id}: marker #{marker.inspect} not in fixture"
      end

      case entry.task
      when "lesson"
        assert entry.sections["topic"].present?, "#{entry.id}: prompt needs a topic section"
      when "nova"
        assert_includes %w[answer revise], entry["expect_action"], "#{entry.id}: bad expect_action"
        assert_includes entry["checks"], "nova-action-#{entry['expect_action']}", "#{entry.id}: action check missing"
        assert entry["must_mention"].present?, "#{entry.id}: nova cases need must_mention"
        %w[request_text section_html lesson_html].each do |section|
          assert entry.sections[section].present?, "#{entry.id}: prompt needs a #{section} section"
        end
      when "feedback"
        assert_includes %w[correct needs_practice], entry["expect_outcome"], "#{entry.id}: bad expect_outcome"
        assert entry["must_mention"].present?, "#{entry.id}: feedback cases need must_mention"
        %w[question expected student_response].each do |section|
          assert entry.sections[section].present?, "#{entry.id}: prompt needs a #{section} section"
        end
      end
    end
  end

  test "cases drive the real teaching prompts with the declared language" do
    TeachingEval.cases.each do |entry|
      adapter = TeachingEval::CaptureAdapter.new
      result = Ai::Client.with_adapter(adapter) { TeachingEval.generate(entry) }

      assert_includes adapter.instructions, "Course language: #{entry.language}.",
        "#{entry.id}: instructions carry the wrong language wiring"
      assert_includes adapter.prompt, entry.source_name,
        "#{entry.id}: prompt does not carry the case source"
      if entry.task == "lesson"
        assert_includes adapter.prompt, entry.sections.fetch("topic"),
          "#{entry.id}: prompt does not carry the lesson topic"
        # Raises (failing the test) unless the contract example parses.
        Lesson::HtmlDocument.new(result.fetch("html"))
        Lesson::HtmlDocument.new(result.fetch("reference_html"))
      end
    end
  end

  test "README lists every case" do
    readme = File.read(File.join(TeachingEval::ROOT, "README.md"))
    TeachingEval.cases.each do |entry|
      assert_includes readme, "`#{entry.id}`", "#{entry.id}: missing from eval/teaching/README.md"
    end
  end
end
