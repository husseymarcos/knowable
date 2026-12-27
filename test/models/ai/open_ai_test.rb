require "test_helper"

class Ai::OpenAiTest < ActiveSupport::TestCase
  setup do
    @old_key = ENV["OPENAI_API_KEY"]
    ENV["OPENAI_API_KEY"] = "sk-test"
  end

  teardown do
    @old_key ? ENV["OPENAI_API_KEY"] = @old_key : ENV.delete("OPENAI_API_KEY")
    Ai::OpenAi.api_base = nil
    @servers.each(&:finish) if @servers
  end

  test "chat posts system and user messages and maps the response" do
    server = serve([ [ 200, {
      "choices" => [ { "message" => { "content" => "notes" }, "finish_reason" => "stop" } ],
      "usage" => { "prompt_tokens" => 11, "completion_tokens" => 7 }
    } ] ])

    response = Ai::OpenAi.chat(model: "gpt-6-luna", instructions: "Be brief.", prompt: "Motion", max_output_tokens: 100)

    assert_equal "notes", response.content
    assert_equal :stop, response.finish_reason
    assert_equal 11, response.input_tokens
    assert_equal 7, response.output_tokens
    request = server.requests.fetch(0)
    assert_equal "/v1/chat/completions", request.path
    assert_equal "Bearer sk-test", request.headers["authorization"]
    body = JSON.parse(request.body)
    assert_equal "gpt-6-luna", body["model"]
    assert_equal [ { "role" => "system", "content" => "Be brief." }, { "role" => "user", "content" => "Motion" } ], body["messages"]
    assert_equal 100, body["max_completion_tokens"]
  end

  test "embed returns vectors in input order" do
    serve([ [ 200, { "data" => [ { "index" => 1, "embedding" => [ 0.2 ] }, { "index" => 0, "embedding" => [ 0.1 ] } ] } ] ])

    assert_equal [ [ 0.1 ], [ 0.2 ] ], Ai::OpenAi.embed(%w[a b])
  end

  test "429 and 5xx responses map to the transient error classes jobs retry" do
    serve([ [ 429, { "error" => "slow down" } ], [ 503, { "error" => "down" } ] ])

    assert_raises(Ai::OpenAi::RateLimitError) { Ai::OpenAi.embed(%w[a]) }
    assert_raises(Ai::OpenAi::ServerError) { Ai::OpenAi.embed(%w[a]) }
  end

  private
    def serve(responses)
      server = LocalHttpServer.new(responses)
      @servers = (@servers || []) + [ server ]
      Ai::OpenAi.api_base = server.url("/v1")
      server
    end
end
