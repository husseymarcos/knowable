require "test_helper"

class PushSubscriptionTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  setup do
    @old_keys = ENV.values_at("VAPID_PUBLIC_KEY", "VAPID_PRIVATE_KEY")
    key = WebPush.generate_key
    ENV["VAPID_PUBLIC_KEY"] = key.public_key
    ENV["VAPID_PRIVATE_KEY"] = key.private_key
    @session = users(:ada).sessions.create!
    @subscription = @session.push_subscriptions.create!(
      endpoint: "https://fcm.googleapis.com/fcm/send/lock-test",
      p256dh: WebPush.generate_key.public_key,
      auth: Base64.urlsafe_encode64(SecureRandom.random_bytes(16))
    )
    @course = courses(:physics)
    @starts_at = Time.utc(2026, 10, 5, 12, 15)
  end

  teardown do
    %w[VAPID_PUBLIC_KEY VAPID_PRIVATE_KEY].zip(@old_keys).each do |name, value|
      value ? ENV[name] = value : ENV.delete(name)
    end
    @session&.destroy!
  end

  test "sending a reminder does not hold a database transaction or global write lock" do
    open_transactions = []
    sender = lambda do |**|
      open_transactions << ApplicationRecord.connection.open_transactions
      assert_equal 0, open_transactions.last
      @session.update_column(:user_agent, "probe")
      true
    end

    WebPush.stub(:payload_send, sender) do
      @subscription.deliver_class_reminder!(@course, @starts_at)
    end

    assert_equal [0], open_transactions
    assert_equal "probe", @session.reload.user_agent
  end

  test "reminder delivery claims once and sends once" do
    deliveries = 0
    sender = lambda do |**|
      deliveries += 1
      true
    end

    WebPush.stub(:payload_send, sender) do
      @subscription.deliver_class_reminder!(@course, @starts_at)
      @subscription.deliver_class_reminder!(@course, @starts_at)
    end

    assert_equal 1, deliveries
    assert_equal 1, ClassReminderDelivery.count
  end

  test "transient delivery failures release the claim so a later run retries" do
    attempts = 0
    sender = lambda do |**|
      attempts += 1
      raise Timeout::Error, "push service timed out" if attempts == 1
      true
    end

    WebPush.stub(:payload_send, sender) do
      assert_raises(Timeout::Error) do
        @subscription.deliver_class_reminder!(@course, @starts_at)
      end
      assert_equal 0, ClassReminderDelivery.count

      @subscription.deliver_class_reminder!(@course, @starts_at)
    end

    assert_equal 2, attempts
    assert_equal 1, ClassReminderDelivery.count
  end
end
