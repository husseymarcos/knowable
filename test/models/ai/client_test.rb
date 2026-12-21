require "test_helper"

class Ai::ClientTest < ActiveSupport::TestCase
  class Chat
    attr_reader :max_output_tokens
    attr_accessor :response

    def with_instructions(*) = self

    def with_max_output_tokens(tokens)
      @max_output_tokens = tokens
      self
    end
    def ask(*) = response
  end

  test "text requests use the caller's output cap and return raw content" do
    with_chat(finish_reason: :stop, content: "<article>Notes</article>") do |chat|
      assert_equal "<article>Notes</article>", Ai::Client::RubyLLMAdapter.new.chat(model: "model", instructions: "instructions", prompt: "prompt", max_output_tokens: 4_000)
      assert_equal 4_000, chat.max_output_tokens
    end
  end

  test "text requests fall back to a bounded default output" do
    with_chat(finish_reason: :stop, content: "<article>Notes</article>") do |chat|
      Ai::Client::RubyLLMAdapter.new.chat(model: "model", instructions: "instructions", prompt: "prompt")
      assert_equal Ai::Client::DEFAULT_MAX_OUTPUT_TOKENS, chat.max_output_tokens
    end
  end

  test "truncation and provider refusals cannot publish partial notes" do
    [:max_tokens, :content_filter, nil].each do |reason|
      with_chat(finish_reason: reason, content: "<article>Partial") do
        error = assert_raises(RuntimeError) { Ai::Client::RubyLLMAdapter.new.chat(model: "model", instructions: "instructions", prompt: "prompt") }
        assert_includes error.message, "Try a narrower focus"
      end
    end
  end

  test "Luna uses OpenAI without requiring a local model registry entry" do
    with_chat(finish_reason: :stop, content: "<article>Notes</article>") do |chat, options|
      assert_equal "<article>Notes</article>", Ai::Client::RubyLLMAdapter.new.chat(model: "gpt-6-luna", instructions: "instructions", prompt: "prompt")
      assert_equal({ model: "gpt-6-luna", provider: :openai, assume_model_exists: true }, options)
      assert_equal Ai::Client::DEFAULT_MAX_OUTPUT_TOKENS, chat.max_output_tokens
    end
  end

  test "chat instruments model and token usage when provided by the response" do
    events = []
    ActiveSupport::Notifications.subscribed(->(*args) { events << ActiveSupport::Notifications::Event.new(*args) }, "chat.ai_client") do
      with_chat(finish_reason: :stop, content: "<article>Notes</article>", input_tokens: 1200, output_tokens: 450) do
        Ai::Client::RubyLLMAdapter.new.chat(model: "gpt-6-luna", instructions: "instructions", prompt: "prompt")
      end
    end

    assert_equal 1, events.size
    assert_equal 1200, events.first.payload[:input_tokens]
    assert_equal 450, events.first.payload[:output_tokens]
    assert_equal :stop, events.first.payload[:finish_reason]
  end

  private
    def with_chat(**response)
      chat = Chat.new
      chat.response = Struct.new(*response.keys).new(*response.values)
      original = RubyLLM.method(:chat)
      options = {}
      RubyLLM.define_singleton_method(:chat) { |**args| options.replace(args); chat }
      yield chat, options
    ensure
      RubyLLM.define_singleton_method(:chat, original)
    end
end
