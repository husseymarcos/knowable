require "test_helper"

class MagicLinkTest < ActiveSupport::TestCase
  test "can only be consumed once" do
    token = MagicLink.issue_for(users(:ada))
    assert_equal users(:ada), MagicLink.consume(token)
    assert_nil MagicLink.consume(token)
  end

  test "links cannot be consumed at or after their expiry" do
    freeze_time do
      [15.minutes, 16.minutes].each do |elapsed|
        token = MagicLink.issue_for(users(:ada))
        travel elapsed
        assert_nil MagicLink.consume(token), "Token after #{elapsed} seconds"
      end
    end
  end

  test "consume returns nil for an unknown token" do
    assert_nil MagicLink.consume("not-a-real-token")
  end
end
