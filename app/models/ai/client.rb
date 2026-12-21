class Ai::Client
  extend AdapterSwappable

  DEFAULT_MODEL = "gpt-6-luna".freeze
  DEFAULT_MAX_OUTPUT_TOKENS = 8_000
  class RubyLLMAdapter
    def chat(model:, instructions:, prompt:, max_output_tokens: DEFAULT_MAX_OUTPUT_TOKENS)
      options = model == DEFAULT_MODEL ? { provider: :openai, assume_model_exists: true } : {}
      ActiveSupport::Notifications.instrument("chat.ai_client", model: model, max_output_tokens: max_output_tokens) do |payload|
        response = RubyLLM.chat(model: model, **options).with_instructions(instructions).with_max_output_tokens(max_output_tokens).ask(prompt)
        payload[:finish_reason] = response.finish_reason
        payload[:input_tokens] = response.input_tokens if response.respond_to?(:input_tokens)
        payload[:output_tokens] = response.output_tokens if response.respond_to?(:output_tokens)
        raise Generatable::UserError, "Study note generation did not finish. Try a narrower focus and generate again." unless response.finish_reason == :stop

        response.content
      end
    end
  end

  class FakeAdapter
    DEFAULT_SUMMARY = <<~HTML.freeze
      <article><h1>Newtonian Mechanics and Laws of Motion</h1>
      <section><h2>Fundamentals of Motion</h2><p>Classical mechanics studies the motion of bodies based on fundamental laws.</p></section>
      <section><h2>Newton's Three Laws</h2><ul><li>An object remains at rest or in uniform motion unless acted upon.</li><li>Force equals the rate of change of momentum (F = ma).</li><li>For every action, there is an equal and opposite reaction.</li></ul></section>
      <section><h2>Applications and Constraints</h2><p>These laws apply reliably at non-relativistic velocities.</p></section>
      <footer><p>notes.txt</p></footer></article>
    HTML

    attr_accessor :summary_response

    def initialize(summary_response: nil)
      @summary_response = summary_response
    end

    # Teaching tasks answer with their declared contract's example, so the fake
    # cannot drift from the shape the caller accepts.
    def chat(model:, instructions:, prompt:, **)
      task = instructions[/\ATEACH_([A-Z]+)/, 1]&.downcase
      contract = Ai::Teaching::CONTRACTS[task]
      return contract.example_for(prompt).to_json if contract

      @summary_response || DEFAULT_SUMMARY
    end
  end

  mattr_accessor :adapter, default: RubyLLMAdapter.new

  def self.chat(model: DEFAULT_MODEL, **arguments)
    adapter.chat(model: model, **arguments)
  end
end
