require "test_helper"

# The reported failure was an unhandled 500 on the annual button. Whatever the provider was
# actually doing, a student must never hit a crash, and an annual request must never be charged
# on the monthly plan.
class Billing::CheckoutsControllerTest < ActionDispatch::IntegrationTest
  setup { sign_in_as users(:ada) }

  # Stand in for the Lemon Squeezy client: records the variant it was asked for and returns a
  # checkout URL, or raises whatever the test needs.
  class FakeClient
    attr_accessor :variant_id, :raise_with, :url, :passthrough

    def initialize
      @url = "https://shop.knowablestudy.com/checkout/test"
    end

    def call(variant_id:, email:, name:, passthrough:)
      self.variant_id = variant_id
      self.passthrough = passthrough
      raise raise_with if raise_with

      url
    end
  end

  def stub_processor
    @processor = FakeClient.new
    Billing::LemonSqueezy.stub(:create_checkout, @processor) { yield }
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
        @processor.raise_with = Billing::LemonSqueezy::Error.new("https://api.lemonsqueezy.com: token sk_live_SECRET")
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

  test "an unknown interval falls back to monthly rather than to annual" do
    credentials(configured) do
      stub_processor do
        post billing_checkout_path(interval: "weekly")

        assert_equal "1909128", @processor.variant_id
      end
    end
  end

  test "the checkout carries a passthrough that resolves back to the buyer" do
    credentials(configured) do
      stub_processor do
        post billing_checkout_path(interval: "month")

        assert_equal users(:ada), GlobalID::Locator.locate_signed(@processor.passthrough)
      end
    end
  end

  test "a Lemon Squeezy API error is handled rather than raised" do
    credentials(configured) do
      stub_processor do
        @processor.raise_with = Billing::LemonSqueezy::Error.new("Lemon Squeezy API error 422: 'store_id'")
        post billing_checkout_path(interval: "month")

        assert_redirected_to pricing_path
        assert_match(/couldn't reach our payment provider/i, flash[:alert])
      end
    end
  end
end
