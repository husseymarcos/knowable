require "test_helper"
require "fugit"

class RecurringScheduleTest < ActiveSupport::TestCase
  test "production schedules reminders only when both VAPID keys are present" do
    configured = schedule("public", "private")
    assert_equal "every minute", configured.fetch(:class_reminders).fetch(:schedule)
    assert_equal "every 10 minutes", configured.fetch(:exam_period_reminders).fetch(:schedule)

    always = configured.except(:class_reminders, :exam_period_reminders)
    assert_includes always, :deliver_weekly_recaps
    assert_includes always, :clear_solid_queue_finished_jobs

    [ nil, "", " \t" ].each do |blank|
      assert_equal always, schedule(blank, "private")
      assert_equal always, schedule("public", blank)
    end
    assert_equal always, schedule(nil, nil)
  end

  test "weekly recaps are scheduled for Monday mornings only" do
    value = schedule(nil, nil).fetch(:deliver_weekly_recaps).fetch(:schedule)
    assert_equal "at 9am every Monday", value

    # Solid Queue parses with Fugit.parse; prove the result is a Monday cron
    # so a syntax slip cannot silently stop recaps from ever running.
    cron = Fugit.parse(value, multi: :fail)
    assert_instance_of Fugit::Cron, cron
    following = cron.next_time(Time.utc(2026, 12, 27, 12)) # a Sunday
    assert_equal 1, following.wday
    assert_equal 9, following.hour
  end

  private
    def schedule(public_key, private_key)
      previous = ENV.values_at("VAPID_PUBLIC_KEY", "VAPID_PRIVATE_KEY")
      ENV["VAPID_PUBLIC_KEY"], ENV["VAPID_PRIVATE_KEY"] = public_key, private_key
      Rails.application.config_for(:recurring, env: "production")
    ensure
      ENV["VAPID_PUBLIC_KEY"], ENV["VAPID_PRIVATE_KEY"] = previous
    end
end
