require "test_helper"

class ClassRemindersJobTest < ActiveJob::TestCase
  setup do
    travel_to Time.utc(2026, 10, 5, 12)
    @old_keys = ENV.values_at("VAPID_PUBLIC_KEY", "VAPID_PRIVATE_KEY")
    key = WebPush.generate_key
    ENV["VAPID_PUBLIC_KEY"] = key.public_key
    ENV["VAPID_PRIVATE_KEY"] = key.private_key
    @user = users(:ada)
    @user.update!(study_timezone: "America/Argentina/Buenos_Aires")
    @course = courses(:physics)
    @course.update!(class_days: [ 1 ], class_time: "09:10")
    @session = @user.sessions.create!
    @subscription = @session.push_subscriptions.create!(
      endpoint: "https://fcm.googleapis.com/fcm/send/reminder-test",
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

  test "fans due reminders out to one delivery job per subscription and course" do
    starts_at = ClassMeetings.new(@course, clock: StudyClock.new(@user)).next_at

    assert_enqueued_with(
      job: ClassReminderDeliveryJob,
      queue: "reminders",
      args: [ @subscription.id, @course.id, starts_at.iso8601 ]
    ) do
      ClassRemindersJob.perform_now
    end
  end

  test "does not remind for a class that already started today" do
    @course.update!(class_days: [ 1 ], class_time: "08:00")

    assert_no_enqueued_jobs only: ClassReminderDeliveryJob do
      ClassRemindersJob.perform_now
    end
  end

  test "reminds when the class starts exactly at the window edge" do
    travel_to Time.utc(2026, 10, 5, 11, 55)

    assert_enqueued_with(job: ClassReminderDeliveryJob, queue: "reminders", args: [ @subscription.id, @course.id, "2026-10-05T09:10:00-03:00" ]) do
      ClassRemindersJob.perform_now
    end
  end

  test "does not remind when the class starts exactly now" do
    travel_to Time.utc(2026, 10, 5, 12, 10)

    assert_no_enqueued_jobs only: ClassReminderDeliveryJob do
      ClassRemindersJob.perform_now
    end
  end

  test "reminds for a class starting just after local midnight" do
    travel_to Time.utc(2026, 10, 6, 2, 55)
    @course.update!(class_days: [ 2 ], class_time: "00:05")

    assert_enqueued_with(job: ClassReminderDeliveryJob, queue: "reminders", args: [ @subscription.id, @course.id, "2026-10-06T00:05:00-03:00" ]) do
      ClassRemindersJob.perform_now
    end
  end

  test "does not remind for tomorrow's class while classes are paused today" do
    travel_to Time.utc(2026, 10, 6, 2, 55)
    @course.update!(class_days: [ 2 ], class_time: "00:05")
    create_exam_period

    assert_no_enqueued_jobs only: ClassReminderDeliveryJob do
      ClassRemindersJob.perform_now
    end
  end

  test "skips courses without a class time" do
    @course.update!(class_days: [], class_time: nil)

    assert_no_enqueued_jobs only: ClassReminderDeliveryJob do
      ClassRemindersJob.perform_now
    end
  end

  test "scan and queued deliveries send each reminder once" do
    deliveries = 0
    sender = lambda do |**|
      deliveries += 1
      true
    end

    WebPush.stub(:payload_send, sender) do
      perform_enqueued_jobs do
        ClassRemindersJob.perform_now
        ClassRemindersJob.perform_now
      end
    end

    assert_equal 1, deliveries
    assert_equal 1, ClassReminderDelivery.count
  end

  test "does not enqueue again once a delivery has claimed the reminder" do
    starts_at = ClassMeetings.new(@course, clock: StudyClock.new(@user)).next_at
    @subscription.class_reminder_deliveries.create!(course: @course, starts_at: starts_at)

    assert_no_enqueued_jobs only: ClassReminderDeliveryJob do
      ClassRemindersJob.perform_now
    end
  end

  test "enqueues again after a failed delivery releases the claim" do
    starts_at = ClassMeetings.new(@course, clock: StudyClock.new(@user)).next_at
    @subscription.class_reminder_deliveries.create!(course: @course, starts_at: starts_at)
    ClassReminderDelivery.release(push_subscription: @subscription, course: @course, starts_at: starts_at)

    assert_enqueued_with(
      job: ClassReminderDeliveryJob,
      queue: "reminders",
      args: [ @subscription.id, @course.id, starts_at.iso8601 ]
    ) do
      ClassRemindersJob.perform_now
    end
  end

  test "enqueues when only a different class start was claimed" do
    starts_at = ClassMeetings.new(@course, clock: StudyClock.new(@user)).next_at
    @subscription.class_reminder_deliveries.create!(course: @course, starts_at: starts_at + 1.day)

    assert_enqueued_with(
      job: ClassReminderDeliveryJob,
      queue: "reminders",
      args: [ @subscription.id, @course.id, starts_at.iso8601 ]
    ) do
      ClassRemindersJob.perform_now
    end
  end

  test "does not scan for class reminders during an exam period" do
    create_exam_period

    assert_no_enqueued_jobs only: ClassReminderDeliveryJob do
      ClassRemindersJob.perform_now
    end
  end

  test "does not deliver a queued class reminder during an exam period" do
    create_exam_period
    deliveries = 0
    sender = lambda do |**|
      deliveries += 1
      true
    end

    WebPush.stub(:payload_send, sender) do
      ClassReminderDeliveryJob.perform_now(@subscription.id, @course.id, Time.utc(2026, 10, 5, 12, 10).iso8601)
    end

    assert_equal 0, deliveries
    assert_equal 0, ClassReminderDelivery.count
  end

  private
    def create_exam_period
      @user.exam_periods.create!(
        starts_on: Date.new(2026, 10, 5), ends_on: Date.new(2026, 10, 9),
        break_ends_on: Date.new(2026, 10, 16), daily_minutes: 120
      )
    end
end
