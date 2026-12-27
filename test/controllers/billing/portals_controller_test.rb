require "test_helper"

# The portal has to reach the same subscriptions the entitlement policy counts, otherwise a
# student whose cancellation is still inside the paid period loses the only route to resume it.
#
# Billing::Subscription resolves portal_url through the processor over the network. The
# fixture subscriptions stand in for processor records, so the lookup is short-circuited
# rather than faked in the controller.
module StubbedPortalUrl
  def portal_url
    "https://billing.lemonsqueezy.com/#{processor_id}" if processor_id.to_s.start_with?("sub_")
  end
end
Billing::Subscription.prepend(StubbedPortalUrl)

class Billing::PortalsControllerTest < ActionDispatch::IntegrationTest
  setup { sign_in_as users(:ada) }

  test "a cancelled subscription inside its paid period can still reach the portal" do
    subscription = subscription_for(users(:ada), status: :canceled, ends_at: 20.days.from_now)

    post billing_portal_path

    assert_response :redirect
    assert_match subscription.processor_id, response.location
  end

  test "the portal refuses once the paid period has ended" do
    subscription_for(users(:ada), status: :canceled, ends_at: 1.day.ago)

    post billing_portal_path

    assert_response :bad_request
  end

  test "the portal refuses a subscription that was never paid for" do
    subscription_for(users(:ada), status: :unpaid, ends_at: 20.days.from_now)

    post billing_portal_path

    assert_response :bad_request
  end

  test "a user with no subscription at all is refused" do
    post billing_portal_path

    assert_response :bad_request
  end
end
