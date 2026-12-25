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

  test "truncation and provider refusals cannot publish partial notes" do
    [:max_tokens, :content_filter, nil].each do |reason|
      with_chat(finish_reason: reason, content: "<article>Partial") do
        error = assert_raises(RuntimeError) { Ai::Client::RubyLLMAdapter.new.chat(model: "model", instructions: "instructions", prompt: "prompt") }
        assert_includes error.message, "Try a narrower focus"
      end
    end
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
