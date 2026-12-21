require "test_helper"

class PlanTest < ActiveSupport::TestCase
  test "allows? is true below the cap and false at it" do
    plan = Plan.new(tier: :free)

    assert plan.allows?(:summaries, current: 2)
    refute plan.allows?(:summaries, current: 3)
  end

  test "allows? is always true for an unlimited resource" do
    plan = Plan.new(tier: :pro)

    assert plan.allows?(:courses, current: 10_000)
    assert plan.allows?(:summaries, current: 10_000)
  end
end
