require "test_helper"

# The reported failure was an unhandled 500 on the annual button. Whatever the provider was
# actually doing, a student must never hit a crash, and an annual request must never be charged
# on the monthly plan.
class Billing::CheckoutsControllerTest < ActionDispatch::IntegrationTest
  setup { sign_in_as users(:ada) }

  # Stand in for the processor: records the variant it was asked for and returns a checkout URL,
  # or raises whatever the test needs.
  class FakeProcessor
    attr_accessor :variant_id, :raise_with, :url

    def initialize
      @url = "https://shop.knowablestudy.com/checkout/test"
    end

    def checkout(variant_id:, checkout_data:)
      self.variant_id = variant_id
      raise raise_with if raise_with

      Struct.new(:url).new(url)
    end
  end

  def stub_processor
    @processor = FakeProcessor.new
    user = users(:ada)
    # Current is reset after each request, including the sign-in request in setup.
    Current.stub(:user, user) do
      user.stub(:payment_processor, @processor) { yield }
    end
  end

  def credentials(overrides)
    # OrderedOptions responds to #call; return it explicitly so stub treats it as a value.
    Rails.application.credentials.stub(:lemon_squeezy, -> { overrides }) { yield }
  end

  def configured(monthly: "1909128", annual: "1909129", legacy: nil)
    ActiveSupport::OrderedOptions.new.update(monthly_variant_id: monthly, annual_variant_id: annual, variant_id: legacy)
  end

  test "monthly and annual select their own distinct variant" do
    credentials(configured) do
      stub_processor do
        post billing_checkout_path(interval: "month")
        assert_equal "1909128", @processor.variant_id

        post billing_checkout_path(interval: "year")
        assert_equal "1909129", @processor.variant_id
      end
    end
  end

  test "an unconfigured annual plan says so instead of charging monthly" do
    credentials(configured(annual: nil)) do
      stub_processor do
        post billing_checkout_path(interval: "year")

        assert_nil @processor.variant_id, "annual must not fall back to another plan"
        assert_redirected_to pricing_path
        assert_match(/annual billing is not available/i, flash[:alert])
      end
    end
  end

  test "a provider failure does not raise and does not name the provider" do
    credentials(configured) do
      stub_processor do
        @processor.raise_with = Faraday::ConnectionFailed.new("https://api.lemonsqueezy.com: token sk_live_SECRET")
        post billing_checkout_path(interval: "year")

        assert_redirected_to pricing_path
        assert_match(/couldn't reach our payment provider/i, flash[:alert])
        assert_no_match(/lemonsqueezy|sk_live_SECRET|token/i, flash[:alert])
      end
    end
  end

  test "an untrusted checkout URL is handled rather than raised" do
    credentials(configured) do
      stub_processor do
        @processor.url = "https://evil.example.com/steal"
        post billing_checkout_path(interval: "year")

        assert_redirected_to pricing_path
        assert_match(/couldn't reach our payment provider/i, flash[:alert])
      end
    end
  end

  test "monthly still works when only the legacy variant is configured" do
    credentials(configured(monthly: nil, legacy: "1909000")) do
      stub_processor do
        post billing_checkout_path(interval: "month")

        assert_equal "1909000", @processor.variant_id
        assert_redirected_to "https://shop.knowablestudy.com/checkout/test"
      end
    end
  end

  test "an unknown interval falls back to monthly rather than to annual" do
    credentials(configured) do
      stub_processor do
        post billing_checkout_path(interval: "weekly")

        assert_equal "1909128", @processor.variant_id
      end
    end
  end

  # The fake processor above hides the real Pay customer. Production once returned a 500 because
  # the Lemon Squeezy client gem was missing, so this path runs the real customer and stubs only
  # the API call.
  test "the real Lemon Squeezy customer builds the checkout" do
    users(:ada).set_payment_processor(:lemon_squeezy, processor_id: "ls_customer_1")
    requested = nil
    create = ->(**options) { requested = options; Struct.new(:url).new("https://shop.knowablestudy.com/checkout/real") }

    credentials(configured) do
      ::LemonSqueezy::Checkout.stub(:create, create) do
        post billing_checkout_path(interval: "month")
      end
    end

    assert_equal "1909128", requested[:variant_id]
    assert_redirected_to "https://shop.knowablestudy.com/checkout/real"
  end

  # Pay does not wrap API errors from checkout, so the client's own error reaches the controller.
  test "a Lemon Squeezy API error is handled rather than raised" do
    credentials(configured) do
      stub_processor do
        @processor.raise_with = ::LemonSqueezy::Error.new("Error 422: Unprocessable Entity. 'store_id'")
        post billing_checkout_path(interval: "month")

        assert_redirected_to pricing_path
        assert_match(/couldn't reach our payment provider/i, flash[:alert])
      end
    end
  end

  test "checkout is not offered to a signed-out visitor" do
    delete session_path

    post billing_checkout_path(interval: "year")

    assert_redirected_to login_path(return_to: "/billing/checkout?interval=year")
  end
end
