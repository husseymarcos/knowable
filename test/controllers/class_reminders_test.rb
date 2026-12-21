require "test_helper"

class ClassRemindersTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.utc(2026, 10, 5, 12)
    @user = users(:ada)
    @user.update!(study_timezone: "America/Argentina/Buenos_Aires")
    sign_in_as @user
    @course = courses(:physics)
    @course.update!(class_days: [1], class_time: "09:10")
    key = WebPush.generate_key
    @old_keys = ENV.values_at("VAPID_PUBLIC_KEY", "VAPID_PRIVATE_KEY")
    ENV["VAPID_PUBLIC_KEY"] = key.public_key
    ENV["VAPID_PRIVATE_KEY"] = key.private_key
    @subscription = { endpoint: "https://fcm.googleapis.com/fcm/send/test-browser", keys: { p256dh: WebPush.generate_key.public_key, auth: Base64.urlsafe_encode64(SecureRandom.random_bytes(16)) } }
  end

  teardown do
    %w[VAPID_PUBLIC_KEY VAPID_PRIVATE_KEY].zip(@old_keys).each { |name, value| value ? ENV[name] = value : ENV.delete(name) }
  end

  test "class time saves through onboarding and next class uses the student's timezone" do
    sign_in_as users(:new_student)
    post onboarding_path, params: { course: { name: "Biology", class_days: ["", "2"], class_time: "14:30" } }
    assert_redirected_to onboarding_path
    assert_equal "14:30", users(:new_student).courses.find_by!(name: "Biology").class_time
    sign_in_as @user
    get home_path
    assert_select ".next-class-reminder b a[href=?]", course_path(@course), text: "Physics"
    assert_select ".next-class-reminder time[datetime='2026-10-05T09:10:00-03:00']", "9:10 AM"
    assert_equal Time.utc(2026, 10, 12, 12, 10), ClassMeetings.new(@course, clock: StudyClock.new(@course.user)).next_at(from: Time.utc(2026, 10, 5, 12, 11))
    @course.class_time = "25:99"
    assert_not @course.valid?
  end

  test "push signup rejects arbitrary network destinations and is scoped to the signed in browser session" do
    post push_subscription_path, params: { subscription: @subscription.merge(endpoint: "https://127.0.0.1/private") }, as: :json
    assert_response :unprocessable_content
    assert_equal 0, PushSubscription.count
    post push_subscription_path, params: { subscription: @subscription }, as: :json
    assert_response :created
    get push_subscription_path
    assert_equal true, response.parsed_body["enabled"]
    sign_in_as users(:grace)
    delete push_subscription_path, params: { endpoint: @subscription[:endpoint] }, as: :json
    assert_equal 1, PushSubscription.count
    sign_in_as @user
    # Enabling again binds this browser to its current authenticated session.
    post push_subscription_path, params: { subscription: @subscription }, as: :json
    delete session_path
    assert_equal 0, PushSubscription.count
  end

  test "push delivery encrypts reminders once per class and expires them at class time" do
    post push_subscription_path, params: { subscription: @subscription }, as: :json
    delivered = []
    original = WebPush::Request.instance_method(:perform)
    WebPush::Request.define_method(:perform) do
      delivered << { headers: headers, body: body }
      true
    end
    perform_enqueued_jobs { ClassRemindersJob.perform_now }
    perform_enqueued_jobs { ClassRemindersJob.perform_now }
    assert_equal 1, delivered.size
    assert_equal "aes128gcm", delivered.first[:headers]["Content-Encoding"]
    assert_equal "600", delivered.first[:headers]["Ttl"]
    assert_not_includes delivered.first[:body], "Physics"
    travel_to Time.utc(2026, 10, 5, 12, 11)
    perform_enqueued_jobs { ClassRemindersJob.perform_now }
    assert_equal 1, delivered.size
  ensure
    WebPush::Request.define_method(:perform, original) if original
  end
end
