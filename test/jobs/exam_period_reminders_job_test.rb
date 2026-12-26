require "test_helper"

class ExamPeriodRemindersJobTest < ActiveJob::TestCase
  setup do
    travel_to Time.utc(2026, 10, 5, 12)
    @old_keys = ENV.values_at("VAPID_PUBLIC_KEY", "VAPID_PRIVATE_KEY")
    key = WebPush.generate_key
    ENV["VAPID_PUBLIC_KEY"] = key.public_key
    ENV["VAPID_PRIVATE_KEY"] = key.private_key
    @user = users(:ada)
    @user.update!(study_timezone: "America/Argentina/Buenos_Aires")
    @course = courses(:physics)
    @course.exams.create!(title: "Physics final", date: Date.new(2026, 10, 9))
    @user.exam_periods.create!(
      starts_on: Date.new(2026, 10, 5), ends_on: Date.new(2026, 10, 16),
      break_ends_on: Date.new(2026, 10, 23), daily_minutes: 120
    )
    @session = @user.sessions.create!
    @subscription = @session.push_subscriptions.create!(
      endpoint: "https://fcm.googleapis.com/fcm/send/exam-period-reminder-test",
      p256dh: WebPush.generate_key.public_key,
      auth: Base64.urlsafe_encode64(SecureRandom.random_bytes(16))
    )
  end

  teardown do
    %w[VAPID_PUBLIC_KEY VAPID_PRIVATE_KEY].zip(@old_keys).each do |name, value|
      value ? ENV[name] = value : ENV.delete(name)
    end
    @session&.destroy!
  end

  test "enqueues the morning reminder at 8am in the student's time zone" do
    travel_to Time.utc(2026, 10, 6, 11) do
      assert_enqueued_with(
        job: ExamPeriodReminderDeliveryJob, queue: "reminders",
        args: [ @subscription.id, "morning", "2026-10-06" ]
      ) do
        ExamPeriodRemindersJob.perform_now
      end
    end
  end

  test "enqueues the exam-eve reminder at 7pm the evening before a final" do
    travel_to Time.utc(2026, 10, 8, 22) do
      assert_enqueued_with(
        job: ExamPeriodReminderDeliveryJob, queue: "reminders",
        args: [ @subscription.id, "exam_eve", "2026-10-08" ]
      ) do
        ExamPeriodRemindersJob.perform_now
      end
    end
  end

  test "stays quiet outside the two reminder windows" do
    travel_to Time.utc(2026, 10, 6, 12) do
      assert_no_enqueued_jobs only: ExamPeriodReminderDeliveryJob do
        ExamPeriodRemindersJob.perform_now
      end
    end
  end

  test "sends nothing during the break" do
    travel_to Time.utc(2026, 10, 17, 11) do
      assert_no_enqueued_jobs only: ExamPeriodReminderDeliveryJob do
        ExamPeriodRemindersJob.perform_now
      end
    end
  end

  test "sends a reminder once per subscription and day" do
    travel_to Time.utc(2026, 10, 6, 11) do
      deliveries = []
      sender = lambda do |**options|
        deliveries << JSON.parse(options.fetch(:message))
        true
      end

      WebPush.stub(:payload_send, sender) do
        perform_enqueued_jobs do
          ExamPeriodRemindersJob.perform_now
          ExamPeriodRemindersJob.perform_now
        end
      end

      assert_equal 1, deliveries.size
      assert_equal "Today's exam plan", deliveries.first.fetch("title")
      assert_equal "No lessons today · Physics final in 3 days", deliveries.first.fetch("body")
      assert_equal 1, ExamPeriodReminderDelivery.count
    end
  end

  test "already-delivered reminders skip the deliverable computation" do
    @subscription.exam_period_reminder_deliveries.create!(kind: "morning", remind_on: Date.new(2026, 10, 6))

    travel_to Time.utc(2026, 10, 6, 11) do
      assert_no_enqueued_jobs only: ExamPeriodReminderDeliveryJob do
        assert_queries_match(/"exams"/, count: 0) do
          ExamPeriodRemindersJob.perform_now
        end
      end
    end
  end

  test "a queued delivery sends nothing during the break" do
    deliveries = 0
    sender = lambda do |**|
      deliveries += 1
      true
    end

    WebPush.stub(:payload_send, sender) do
      ExamPeriodReminderDeliveryJob.perform_now(@subscription.id, "morning", "2026-10-17")
    end

    assert_equal 0, deliveries
    assert_equal 0, ExamPeriodReminderDelivery.count
  end
end
