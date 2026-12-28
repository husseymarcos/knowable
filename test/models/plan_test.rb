require "test_helper"

class PlanTest < ActiveSupport::TestCase
  test "remaining_for is the cap minus the current count, nil when unlimited" do
    assert_equal 7, Plan.new(tier: :free).remaining_for(:materials, current: 3)
    assert_equal 0, Plan.new(tier: :free).remaining_for(:materials, current: Plan::FREE_MATERIAL_LIMIT)
    assert_nil Plan.new(tier: :pro).remaining_for(:summaries, current: 3)
    assert_nil Plan.new(tier: :pro).remaining_for(:courses, current: 3)
  end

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
