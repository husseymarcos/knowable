require "test_helper"

class Billing::LemonSqueezyTest < ActiveSupport::TestCase
  setup do
    @old_env = ENV.values_at("LEMON_SQUEEZY_API_KEY", "LEMON_SQUEEZY_STORE_ID")
    ENV["LEMON_SQUEEZY_API_KEY"] = "ls_key"
    ENV["LEMON_SQUEEZY_STORE_ID"] = "store_9"
  end

  teardown do
    %w[LEMON_SQUEEZY_API_KEY LEMON_SQUEEZY_STORE_ID].zip(@old_env).each do |name, value|
      value ? ENV[name] = value : ENV.delete(name)
    end
    Billing::LemonSqueezy.api_base = nil
    @servers.each(&:finish) if @servers
  end

  test "create_checkout posts the JSON:API envelope and returns the checkout url" do
    server = serve([ [ 201, { "data" => { "attributes" => { "url" => "https://shop.knowablestudy.com/checkout/x" } } } ] ])

    url = Billing::LemonSqueezy.create_checkout(variant_id: "1909128", email: "a@example.com", name: "Ada", passthrough: "sgid-1")

    assert_equal "https://shop.knowablestudy.com/checkout/x", url
    request = server.requests.fetch(0)
    assert_equal "/v1/checkouts", request.path
    assert_equal "Bearer ls_key", request.headers["authorization"]
    body = JSON.parse(request.body)
    assert_equal "checkouts", body.dig("data", "type")
    assert_equal "store_9", body.dig("data", "relationships", "store", "data", "id")
    assert_equal "1909128", body.dig("data", "relationships", "variant", "data", "id")
    assert_equal "a@example.com", body.dig("data", "attributes", "checkout_data", "email")
    assert_equal "sgid-1", body.dig("data", "attributes", "checkout_data", "custom", "passthrough")
    assert_includes body.dig("data", "attributes", "product_options", "redirect_url"), "lemon_squeezy_order_id=[order_id]"
  end

  test "subscription_portal_url reads the customer portal url" do
    serve([ [ 200, { "data" => { "attributes" => { "urls" => { "customer_portal" => "https://billing.lemonsqueezy.com/sub_1" } } } } ] ])

    assert_equal "https://billing.lemonsqueezy.com/sub_1", Billing::LemonSqueezy.subscription_portal_url("sub_1")
  end

  test "non-success responses raise the client error" do
    serve([ [ 422, { "errors" => [ { "detail" => "bad store" } ] } ] ])

    error = assert_raises(Billing::LemonSqueezy::Error) do
      Billing::LemonSqueezy.subscription_portal_url("sub_1")
    end
    assert_includes error.message, "422"
  end

  private
    def serve(responses)
      server = LocalHttpServer.new(responses)
      @servers = (@servers || []) + [ server ]
      Billing::LemonSqueezy.api_base = server.url("/v1")
      server
    end
end
