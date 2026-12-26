require "test_helper"

class Ai::TeachingTest < ActiveSupport::TestCase
  test "task contracts accept independent responses and reject unusable outputs" do
    {
      "path" => [{ "milestones" => [{ "title" => "Explain inertia" }] }, { "milestones" => [] }],
      "presentation" => [{ "html" => "<article>Inertia map</article>" }, { "html" => "" }],
      "lesson" => [
        { "html" => "<article>Inertia</article>", "reference_html" => "<article>Reference</article>", "exercises" => [{ "question" => "What changes motion?", "answer" => "A net force." }] },
        { "html" => "<article>Inertia</article>", "reference_html" => "", "exercises" => [] }
      ],
      "nova" => [{ "action" => "answer", "answer" => "A net force changes motion." }, { "action" => "delete", "answer" => "Removed." }],
      "feedback" => [{ "outcome" => "correct", "feedback" => "You identified the net force." }, { "outcome" => "mastered", "feedback" => "Done." }]
    }.each do |task, (valid, invalid)|
      contract = Ai::Teaching::CONTRACTS.fetch(task)
      assert_equal valid, contract.validate!(valid), task
      error = assert_raises(RuntimeError, task) { contract.validate!(invalid) }
      assert_equal "Nova returned an incomplete practice task.", error.message if task == "lesson"
    end
  end

  test "lesson parsing recovers when the model emits raw newlines inside JSON strings" do
    raw = <<~JSON
      {
        "html": "<article><h1>Production planning</h1><section><h2>Formulation</h2><figure class=\\"lesson-formula\\"><pre><code>Welding:  12x_A +  6x_B ≤ 42,000 seconds/week
      Painting:  9x_A +  9x_B ≤ 36,000 seconds/week
      x_A ≥ 0, x_B ≥ 0</code></pre></figure></section></article>",
        "reference_html": "<article><h1>Cheat sheet</h1><section><h2>Constraints</h2><pre>x₁ ≥ 0\tx₂ ≥ 0</pre></section></article>",
        "exercises": [{"question": "Write the welding constraint.", "answer": "12x_A + 6x_B ≤ 42,000"}]
      }
    JSON

    adapter = Class.new do
      define_method(:chat) { |**| raw }
    end.new

    Ai::Client.with_adapter(adapter) do
      result = Ai::Teaching.lesson(topic: "Formulate a production-planning problem", notes: "LP notes")
      assert_includes result.fetch("html"), "Welding:  12x_A +  6x_B ≤ 42,000 seconds/week\nPainting:  9x_A +  9x_B ≤ 36,000 seconds/week"
      assert_includes result.fetch("reference_html"), "x₁ ≥ 0\tx₂ ≥ 0"
      assert_equal 1, result.fetch("exercises").size
    end
  end

  test "recovery preserves escaped quotes, backslashes and Unicode across raw controls" do
    html = %(<pre title="速度">Δv = 速度 🚀\\\r\n\t) * 100
    raw = JSON.generate({ "html" => html, "next" => "x" }).gsub('\\r\\n\\t', "\r\n\t").sub('"x"', "\"a\u0000b\"")

    assert_equal({ "html" => html, "next" => "a\u0000b" }, Ai::Teaching.send(:parse_json, raw))
  end

  test "recovery rejects malformed JSON even with raw controls inside strings" do
    [ %({"html":"a\nb"), %({"html":"a\nb"\u0001}), %({"html":"a\nb" "extra":1}) ].each do |raw|
      assert_raises(JSON::ParserError) { Ai::Teaching.send(:parse_json, raw) }
    end
  end
end
