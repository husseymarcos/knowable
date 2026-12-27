require "test_helper"

class PostHogTest < ActiveSupport::TestCase
  setup do
    @old_api_key = PostHog.api_key
    @old_host = PostHog.host
    PostHog.api_key = "ph_test"
    PostHog.host = "https://us.i.posthog.com"
  end

  teardown do
    PostHog.api_key = @old_api_key
    PostHog.host = @old_host
  end

  test "capture enqueues the event envelope with stringified keys" do
    events = []
    PostHog.stub(:queue, events) do
      PostHog.capture(distinct_id: 7, event: :signed_up, properties: { plan: "pro" })
    end

    assert_equal 1, events.size
    event = events.fetch(0)
    assert_equal "signed_up", event["event"]
    assert_equal "7", event["distinct_id"]
    assert_equal({ "plan" => "pro" }, event["properties"])
    assert event["timestamp"].present?
  end

  test "identify enqueues a dollar-identify event with dollar-set properties" do
    events = []
    PostHog.stub(:queue, events) do
      PostHog.identify(distinct_id: "7", properties: { email: "ada@example.com" })
    end

    event = events.fetch(0)
    assert_equal "$identify", event["event"]
    assert_equal({ "$set" => { "email" => "ada@example.com" } }, event["properties"])
  end

  test "nothing is enqueued without an api key" do
    PostHog.api_key = nil
    events = []

    assert_not PostHog.enabled?
    PostHog.stub(:queue, events) { PostHog.capture(distinct_id: "7", event: "x") }
    assert_empty events
  end

  test "post_batch posts the api key and batch to the batch endpoint" do
    server = LocalHttpServer.new([ [ 200, {} ] ])
    PostHog.host = server.url
    batch = [ { "event" => "signed_up", "distinct_id" => "7" } ]

    PostHog.post_batch(batch)
    server.finish

    request = server.requests.fetch(0)
    assert_equal "/batch/", request.path
    body = JSON.parse(request.body)
    assert_equal "ph_test", body["api_key"]
    assert_equal batch, body["batch"]
  end
end
