require "test_helper"

class Billing::WebhooksControllerTest < ActionDispatch::IntegrationTest
  SIGNING_SECRET = "whsec_test_secret"

  setup do
    @old_secret = ENV["LEMON_SQUEEZY_SIGNING_SECRET"]
    ENV["LEMON_SQUEEZY_SIGNING_SECRET"] = SIGNING_SECRET
  end

  teardown { @old_secret ? ENV["LEMON_SQUEEZY_SIGNING_SECRET"] = @old_secret : ENV.delete("LEMON_SQUEEZY_SIGNING_SECRET") }

  test "a signed subscription_created makes the buyer Pro" do
    assert_difference -> { Billing::Subscription.count }, 1 do
      assert_difference -> { Billing::Customer.count }, 1 do
        post_webhook(event_name: "subscription_created", status: "active")
      end
    end

    assert_response :ok
    assert users(:ada).reload.pro?
    customer = Billing::Customer.find_by!(processor_id: "98765")
    assert_equal users(:ada), customer.owner
  end

  test "an unsigned event is rejected and stores nothing" do
    assert_no_difference -> { Billing::Subscription.count } do
      post_webhook(event_name: "subscription_created", status: "active", signature: "0" * 64)
    end

    assert_response :unauthorized
    assert_not users(:ada).reload.pro?
  end

  test "a cancelled subscription inside its paid period stays Pro" do
    post_webhook(event_name: "subscription_created", status: "active")
    assert users(:ada).reload.pro?

    post_webhook(event_name: "subscription_updated", status: "cancelled", ends_at: 20.days.from_now)

    assert_response :ok
    subscription = Billing::Subscription.find_by!(processor_id: "12345")
    assert_equal "active", subscription.status
    assert users(:ada).reload.pro?
  end

  test "an expired cancellation ends Pro" do
    post_webhook(event_name: "subscription_created", status: "active")

    post_webhook(event_name: "subscription_updated", status: "cancelled", ends_at: 1.day.ago)

    assert_response :ok
    subscription = Billing::Subscription.find_by!(processor_id: "12345")
    assert_equal "canceled", subscription.status
    assert_not users(:ada).reload.pro?
  end

  test "an event for a known Lemon Squeezy customer syncs without a passthrough" do
    Billing::Customer.create!(owner: users(:ada), processor: "lemon_squeezy", processor_id: "98765", default: true)

    assert_difference -> { Billing::Subscription.count }, 1 do
      post_webhook(event_name: "subscription_created", status: "active", passthrough: nil)
    end

    assert_response :ok
    assert users(:ada).reload.pro?
  end

  test "a repeated event updates the same subscription instead of duplicating it" do
    post_webhook(event_name: "subscription_created", status: "active")

    assert_no_difference -> { Billing::Subscription.count } do
      post_webhook(event_name: "subscription_updated", status: "past_due")
    end

    assert_equal "past_due", Billing::Subscription.find_by!(processor_id: "12345").status
  end

  private
    def post_webhook(event_name:, status:, ends_at: nil, passthrough: users(:ada).to_sgid.to_s, signature: nil)
      body = {
        "meta" => {
          "event_name" => event_name,
          "custom_data" => (passthrough ? { "passthrough" => passthrough } : {})
        },
        "data" => {
          "type" => "subscriptions",
          "id" => "12345",
          "attributes" => {
            "status" => status,
            "renews_at" => 1.month.from_now.iso8601,
            "ends_at" => ends_at&.iso8601,
            "trial_ends_at" => nil,
            "pause" => nil,
            "customer_id" => "98765",
            "first_subscription_item" => { "price_id" => "price_pro", "quantity" => 1 },
            "created_at" => 1.day.ago.iso8601,
            "updated_at" => Time.current.iso8601
          },
          "relationships" => {
            "customer" => { "data" => { "type" => "customers", "id" => "98765" } }
          }
        }
      }.to_json
      signature ||= OpenSSL::HMAC.hexdigest("sha256", SIGNING_SECRET, body)

      post "/webhooks/lemon_squeezy",
        params: body,
        headers: { "CONTENT_TYPE" => "application/json", "X-Signature" => signature }
    end
end
