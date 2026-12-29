# Deterministic checks over live teaching-eval output. These prove the
# properties a regex can prove — output language, citations, HTML validity,
# exercise shape, Nova action scope, feedback outcome — while expect.md
# carries the judgement calls (depth, correctness of the derivation) that
# only a reader or an LLM judge can score. Each checker returns failure
# strings; an empty list is a pass.
require "nokogiri"

module TeachingEval
  module Checks
    NAMES = %w[
      html-valid language-en language-es citations exercises-transfer mentions no-forbidden
      nova-action-answer nova-action-revise nova-markers
      feedback-outcome feedback-markers
    ].freeze

    SPANISH_WORDS = %w[el la los las de del que en un una para con por se es son como este esta].to_set.freeze
    ENGLISH_WORDS = %w[the and of to a an is are for with in on as this that].to_set.freeze
    ENGLISH_LABELS = [ "Check your understanding", "Pause and predict", "Worked example", "Common mistake", "Key idea" ].freeze
    SPANISH_LABELS = [ "Comprueba tu comprensión", "Pausa y predice", "Ejemplo resuelto", "Error frecuente", "Idea clave" ].freeze
    RECALL_OPENER = /\A\s*(define|list|name|state|enumerate)\b/i

    module_function

    def run(entry, result)
      entry.fetch("checks", []).flat_map { |name| run_one(name, entry, result) }
    end

    def run_one(name, entry, result)
      raise "Unknown teaching eval check: #{name}" unless NAMES.include?(name)

      send(name.tr("-", "_"), entry, result)
    rescue StudyDocument::InvalidContent => error
      [ "invalid HTML: #{error.message}" ]
    end

    def html_valid(entry, result)
      failures = []
      document = Lesson::HtmlDocument.new(result.fetch("html"))
      Lesson::HtmlDocument.new(result.fetch("reference_html"))
      failures << "lesson title is blank" if document.title.blank?
      count = document.sections.size
      failures << "lesson has #{count} sections (expected 3-6)" unless count.between?(3, 6)
      failures
    end

    def language_en(entry, result) = language_failures("en", student_text(result))

    def language_es(entry, result) = language_failures("es", student_text(result))

    def citations(entry, result)
      student_text(result).include?(entry.source_name) ? [] : [ "no citation of #{entry.source_name}" ]
    end

    def exercises_transfer(_entry, result)
      exercises = result.fetch("exercises")
      failures = []
      failures << "#{exercises.size} exercises (expected 1-8)" unless exercises.size.between?(1, 8)
      recall = exercises.count { |exercise| exercise.fetch("question").match?(RECALL_OPENER) }
      failures << "#{recall} recall-only exercise(s) (define/list/name/state)" if recall.positive?
      short = exercises.count { |exercise| exercise.fetch("answer").length < 80 }
      failures << "#{short} exercise answer(s) under 80 characters (reasoning expected)" if short.positive?
      failures
    end

    def mentions(entry, result)
      marker_failures(entry, student_text(result))
    end

    def no_forbidden(entry, result)
      text = student_text(result)
      Array(entry["forbidden"]).select { |term| text.include?(term) }
        .map { |term| "forbidden source artifact retained: #{term}" }
    end

    def nova_action_answer(entry, result)
      failures = []
      failures << "action is #{result['action'].inspect} (expected \"answer\")" unless result["action"] == "answer"
      failures
    end

    def nova_action_revise(entry, result)
      failures = []
      failures << "action is #{result['action'].inspect} (expected \"revise\")" unless result["action"] == "revise"
      return failures if result["action"] != "revise"

      revised = parse_single_section(result["section_html"])
      supplied = parse_single_section(entry.sections.fetch("section_html"))
      failures << "revised section is not a single <section>" if revised.nil?
      if revised && supplied
        failures << "revised h2 #{revised.at_css('h2')&.text.inspect} != supplied #{supplied.at_css('h2')&.text.inspect}" unless revised.at_css("h2")&.text == supplied.at_css("h2")&.text
        failures << "revised section dropped the #{entry.source_name} citation" if supplied.text.include?(entry.source_name) && !revised.text.include?(entry.source_name)
      end
      failures
    end

    def nova_markers(entry, result)
      marker_failures(entry, "#{result['answer']} #{result['section_html']}")
    end

    def feedback_outcome(entry, result)
      expected = entry.fetch("expect_outcome")
      failures = []
      failures << "outcome is #{result['outcome'].inspect} (expected #{expected.inspect})" unless result["outcome"] == expected
      if expected == "needs_practice"
        follow_up = result["follow_up"]
        usable = follow_up.is_a?(Hash) && [ follow_up["question"], follow_up["answer"] ].all? { |value| value.is_a?(String) && value.present? }
        failures << "needs_practice without a usable follow_up question/answer" unless usable
      elsif result["outcome"] == "correct"
        failures << "correct outcome must carry an empty follow_up" if result["follow_up"].present?
      end
      failures
    end

    def feedback_markers(entry, result)
      follow_up = result["follow_up"]
      extra = follow_up.is_a?(Hash) ? "#{follow_up['question']} #{follow_up['answer']}" : ""
      marker_failures(entry, "#{result['feedback']} #{extra}")
    end

    def marker_failures(entry, text)
      Array(entry["must_mention"]).filter_map do |pattern|
        profile = Regexp.new(pattern)
        "missing /#{pattern}/" unless text.match?(profile)
      end
    end

    def parse_single_section(html)
      return nil unless html.is_a?(String)

      fragment = Nokogiri::HTML5.fragment(html, max_errors: 50)
      children = fragment.children.reject { |node| node.text? && node.text.strip.empty? }
      return nil unless fragment.errors.empty? && children.size == 1 && children.first.name == "section"

      children.first
    end

    def student_text(result)
      parts = [ result["html"], result["reference_html"], result["section_html"] ]
      parts += Array(result["exercises"]).flat_map { |exercise| [ exercise["question"], exercise["answer"] ] }
      parts.compact.join("\n")
    end

    # Code and proper names legitimately stay in the source language
    # (Ai::Teaching::RULES), so code blocks are excluded before counting.
    def language_failures(language, text)
      prose = text.gsub(%r{<pre>.*?</pre>}m, " ").gsub(%r{<code>.*?</code>}m, " ")
      words = prose.downcase.scan(/[a-záéíóúñ]+/)
      spanish = words.count { |word| SPANISH_WORDS.include?(word) }
      english = words.count { |word| ENGLISH_WORDS.include?(word) }
      failures = []
      if language == "es"
        failures << "output reads as English (en=#{english}, es=#{spanish})" if english >= spanish
        failures += ENGLISH_LABELS.select { |label| prose.include?(label) }.map { |label| "English label retained: #{label}" }
      else
        failures << "output reads as Spanish (es=#{spanish}, en=#{english})" if spanish >= english
        failures += SPANISH_LABELS.select { |label| prose.include?(label) }.map { |label| "Spanish label retained: #{label}" }
      end
      failures
    end
  end
end
