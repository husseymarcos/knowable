require "test_helper"

class Billing::TrustedRedirectTest < ActiveSupport::TestCase
  test "accepts the custom shop, provider, and provider subdomains over HTTPS" do
    %w[
      https://shop.knowablestudy.com/checkout/custom/token
      https://lemonsqueezy.com/checkout/buy/token
      https://store.lemonsqueezy.com/checkout/buy/token
    ].each do |url|
      assert_equal url, Billing::TrustedRedirect.verify!(url)
    end
  end

  test "rejects untrusted hosts" do
    assert_raises(Billing::TrustedRedirect::Untrusted) do
      Billing::TrustedRedirect.verify!("https://evil.com/checkout")
    end
  end

  test "rejects non-https schemes" do
    assert_raises(Billing::TrustedRedirect::Untrusted) do
      Billing::TrustedRedirect.verify!("http://lemonsqueezy.com/checkout")
    end
  end

  test "rejects malformed urls" do
    assert_raises(Billing::TrustedRedirect::Untrusted) do
      Billing::TrustedRedirect.verify!("not a url")
    end
  end
end
