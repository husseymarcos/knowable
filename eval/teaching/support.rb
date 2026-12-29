# Shared loading for teaching eval cases. Used by the live runner
# (eval/teaching/run.rb, via bin/runner) and the offline case test
# (test/eval/teaching_cases_test.rb), so both feed Ai::Teaching exactly
# what production feeds it — the same prompts, the same language wiring —
# without a database. NovaMessage and Attempt are replaced by doubles that
# expose only the attributes Ai::Teaching.nova/feedback read.
#
# Each case directory holds:
#   case.yaml  — id, task, language, subject, checks, expectations
#   source.txt — coursework excerpt in the shape Course::Index builds:
#                "Source: <filename>" / "Page: <n>" headers per page group
#   prompt.md  — "## name" sections with the remaining task inputs
#   expect.md  — human/LLM-judge rubric (must / must not / scoring)
require "yaml"

module TeachingEval
  ROOT = File.expand_path(__dir__)
  CASES_DIR = File.join(ROOT, "cases")

  Case = Data.define(:dir, :data) do
    def id = data.fetch("id")
    def task = data.fetch("task")
    def language = data.fetch("course_language")
    def source_name = data.fetch("source_name")
    def source_text = File.read(File.join(dir, data.fetch("source_file")))
    def prompt_text = File.read(File.join(dir, data.fetch("prompt_file")))
    def expect_text = File.read(File.join(dir, data.fetch("expect_file")))

    def sections = TeachingEval.sections(prompt_text)

    def [](key) = data[key]
    def fetch(key, *args) = data.fetch(key, *args)
  end

  # Splits prompt.md on "## name" headings into stripped section strings.
  def self.sections(text)
    text.split(/^## /).filter_map do |chunk|
      name, body = chunk.split("\n", 2)
      [ name.strip, body.strip ] if body && !name.strip.empty?
    end.to_h
  end

  def self.cases
    Dir.glob(File.join(CASES_DIR, "*", "case.yaml")).sort.map do |path|
      Case.new(dir: File.dirname(path), data: YAML.safe_load_file(path, permitted_classes: [ Symbol ]))
    end
  end

  def self.case(id)
    cases.find { |entry| entry.id == id } || raise("Unknown teaching eval case: #{id}")
  end

  # Adapter that records the last instructions/prompt and answers with the
  # task contract's example, so offline runs prove the plumbing (prompts,
  # language wiring, contracts) without a live model.
  class CaptureAdapter
    attr_reader :instructions, :prompt

    def chat(model:, instructions:, prompt:, **)
      @instructions = instructions
      @prompt = prompt
      Ai::Client::FakeAdapter.new.chat(model: model, instructions: instructions, prompt: prompt)
    end
  end

  FakeEntry = Struct.new(:request_text, :answer)
  FakeCourse = Struct.new(:teaching_notes)
  FakeRevision = Struct.new(:html)
  FakeLesson = Struct.new(:reading_language, :source_notes, :course, :nova_messages)
  FakeNovaMessage = Struct.new(:lesson, :base_revision, :selected_text, :request_text)
  FakePreviousAttempt = Struct.new(:response_text, :feedback)
  FakeAttempt = Struct.new(:lesson, :previous_attempt, :exercise, :response_text, :revealed)

  # A relation stand-in: Ai::Teaching.nova chains .ready.order(:id).last(8).
  def self.fake_relation(entries)
    relation = Object.new
    relation.define_singleton_method(:ready) { self }
    relation.define_singleton_method(:order) { |*| self }
    relation.define_singleton_method(:last) { |limit| entries.last(limit) }
    relation
  end

  def self.fake_lesson(entry, previous_entries: [])
    FakeLesson.new(
      entry.language,
      entry.source_text,
      FakeCourse.new(empty_to_nil(entry.sections["teaching_notes"])),
      fake_relation(previous_entries.map { |past| FakeEntry.new(past.fetch("request_text"), past.fetch("answer")) })
    )
  end

  def self.nova_message(entry)
    lesson = fake_lesson(entry, previous_entries: entry.sections["previous"] ? parse_json_section(entry, "previous") : [])
    message = FakeNovaMessage.new(
      lesson,
      FakeRevision.new(entry.sections.fetch("lesson_html")),
      empty_to_nil(entry.sections["selected_text"]),
      entry.sections.fetch("request_text")
    )
    [ message, entry.sections.fetch("section_html") ]
  end

  def self.attempt(entry)
    previous = entry.sections["previous_response"] ? FakePreviousAttempt.new(
      entry.sections.fetch("previous_response"),
      empty_to_nil(entry.sections["previous_feedback"])
    ) : nil
    FakeAttempt.new(
      fake_lesson(entry),
      previous,
      { "question" => entry.sections.fetch("question"), "answer" => entry.sections.fetch("expected") },
      entry.sections.fetch("student_response"),
      entry.sections["revealed"].to_s == "true"
    )
  end

  def self.empty_to_nil(value)
    value.nil? || value.empty? ? nil : value
  end

  def self.parse_json_section(entry, name)
    JSON.parse(entry.sections.fetch(name))
  end

  # Calls the same Ai::Teaching entry point production calls, with the
  # case's inputs. Returns the validated contract result.
  def self.generate(entry)
    case entry.task
    when "lesson"
      Ai::Teaching.lesson(
        topic: entry.sections.fetch("topic"),
        notes: entry.source_text,
        records: empty_to_nil(entry.sections["records"]),
        assessments: empty_to_nil(entry.sections["assessments"]),
        language: entry.language
      )
    when "nova"
      message, section = nova_message(entry)
      Ai::Teaching.nova(message: message, section: section)
    when "feedback"
      Ai::Teaching.feedback(attempt: attempt(entry))
    else
      raise "Unknown teaching eval task: #{entry.task}"
    end
  end
end
