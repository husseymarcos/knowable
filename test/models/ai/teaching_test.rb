require "test_helper"

class Ai::TeachingTest < ActiveSupport::TestCase
  test "all teaching requests load both skill files and preserve their output contracts" do
    requests = []
    adapter = Class.new(Ai::Client::FakeAdapter) do
      define_method(:chat) do |**args|
        requests << args
        super(**args)
      end
    end.new
    skills = %w[teach matt-pocock/teach].map { |name| File.read(Rails.root.join("config/skills", name, "SKILL.md")) }

    Ai::Client.with_adapter(adapter) do
      %w[path lesson nova feedback].each do |task|
        result = Ai::Teaching.call(task, "Course source: notes.txt", language: "es")
        request = requests.last
        assert_kind_of Hash, result
        assert request[:instructions].start_with?("TEACH_#{task.upcase}\n")
        skills.each { |skill| assert_includes request[:instructions], skill }
        assert_includes request[:instructions], "Knowable lesson widgets" if task == "lesson"
        assert_operator request[:instructions].index("Knowable runtime constraints:"), :>, request[:instructions].index(skills.last)
        assert_includes request[:instructions], "Course language: es."
        assert request[:instructions].end_with?("Return only valid JSON, without markdown fences.")
        assert_equal "Course source: notes.txt", request[:prompt]
        assert_equal "gpt-6-luna", request[:model]
        assert_equal Ai::Teaching::OUTPUT_TOKENS.fetch(task), request[:max_output_tokens]
      end
    end
  end

  test "lessons are requested as text first, with widgets as an optional extra" do
    requests = []
    adapter = Class.new do
      define_method(:chat) do |**request|
        requests << request
        Ai::Teaching::CONTRACTS.fetch("lesson").example.to_json
      end
    end.new

    Ai::Client.with_adapter(adapter) { Ai::Teaching.lesson(topic: "Fourier series", notes: "Notes") }

    prompt = requests.sole[:prompt]
    assert_includes prompt, "The lesson is mostly text"
    assert_includes prompt, "Write one problem for each part"
    assert_includes prompt, "Use 0-2 in"
    assert_no_match(/2-5 declarative widgets/, prompt)
    assert_no_match(/2–5 widgets/, requests.sole[:instructions])
  end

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

  test "a task response that breaks its contract never reaches the caller" do
    adapter = Class.new do
      def chat(**) = { "milestones" => [] }.to_json
    end.new

    Ai::Client.with_adapter(adapter) do
      error = assert_raises(RuntimeError) { Ai::Teaching.path(notes: "Notes", topic: "Forces") }
      assert_equal "Nova returned an incomplete path. Please retry.", error.message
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

  test "truly malformed JSON still raises JSON::ParserError" do
    adapter = Class.new do
      def chat(**) = '{"html": "<article>truncated'
    end.new

    Ai::Client.with_adapter(adapter) do
      assert_raises(JSON::ParserError) { Ai::Teaching.lesson(topic: "LP", notes: "Notes") }
    end
  end
end
