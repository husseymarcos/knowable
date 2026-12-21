require "test_helper"

class DismissalTest < ActiveSupport::TestCase
  setup do
    @user = users(:ada)
    @course = courses(:physics)
    travel_to Time.utc(2026, 10, 6, 12)
  end

  test "active dismissals last until the day they resume" do
    @user.dismissals.create!(course: @course, kind: "add_class_times", resumes_on: Date.new(2026, 10, 13))

    assert Dismissal.active(Date.new(2026, 10, 12)).exists?
    assert_not Dismissal.active(Date.new(2026, 10, 13)).exists?
  end
end
