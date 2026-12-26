require "test_helper"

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

  private
    def schedule(public_key, private_key)
      previous = ENV.values_at("VAPID_PUBLIC_KEY", "VAPID_PRIVATE_KEY")
      ENV["VAPID_PUBLIC_KEY"], ENV["VAPID_PRIVATE_KEY"] = public_key, private_key
      Rails.application.config_for(:recurring, env: "production")
    ensure
      ENV["VAPID_PUBLIC_KEY"], ENV["VAPID_PRIVATE_KEY"] = previous
    end
end
