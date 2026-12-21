require "test_helper"

class Ai::BudgetTest < ActiveSupport::TestCase
  setup do
    @user = users(:ada)
    @limit = Ai::Budget::MONTHLY_LIMITS.fetch(:free)
  end

  test "a spent monthly allowance refuses more work" do
    @user.update_columns(ai_usage_month: Time.current.utc.strftime("%Y-%m"), ai_usage_count: @limit)
    budget = Ai::Budget.new(@user)

    assert budget.exceeded?
    assert_equal 0, budget.remaining
    assert_equal Ai::Budget::EXCEEDED_MESSAGE, budget.reserve
    assert_equal @limit, @user.reload.ai_usage_count
  end

  test "a new month resets the allowance before reserving" do
    @user.update_columns(ai_usage_month: 1.month.ago.utc.strftime("%Y-%m"), ai_usage_count: @limit)
    budget = Ai::Budget.new(@user)

    assert_nil budget.reserve

    @user.reload
    assert_equal Time.current.utc.strftime("%Y-%m"), @user.ai_usage_month
    assert_equal 1, @user.ai_usage_count
    assert_equal @limit - 1, budget.remaining
  end
end
