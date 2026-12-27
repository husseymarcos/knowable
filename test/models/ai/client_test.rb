require "test_helper"

class Ai::ClientTest < ActiveSupport::TestCase
  test "truncation and provider refusals cannot publish partial notes" do
    [:max_tokens, :content_filter, nil].each do |reason|
      with_chat(finish_reason: reason, content: "<article>Partial") do
        error = assert_raises(RuntimeError) { Ai::Client::OpenAiAdapter.new.chat(model: "model", instructions: "instructions", prompt: "prompt") }
        assert_includes error.message, "Try a narrower focus"
      end
    end
  end

  test "a finished response returns its content" do
    with_chat(finish_reason: :stop, content: "<article>Done</article>") do
      assert_equal "<article>Done</article>", Ai::Client::OpenAiAdapter.new.chat(model: "model", instructions: "instructions", prompt: "prompt")
    end
  end

  private
    def with_chat(**response)
      struct = Struct.new(*response.keys, keyword_init: true).new(**response)
      original = Ai::OpenAi.method(:chat)
      Ai::OpenAi.define_singleton_method(:chat) { |**_| struct }
      yield
    ensure
      Ai::OpenAi.define_singleton_method(:chat, original)
    end
end
