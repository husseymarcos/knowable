# Monthly allowance for Nova generation work. The counter lives on the user so
# speculative and interactive jobs draw from the same budget, and the month
# rolls over without a migration.
module Ai
  class Budget
    EXCEEDED_MESSAGE = "You have reached this month's Nova generation limit. Try again next month or upgrade for more."
    MONTHLY_LIMITS = { free: 100, pro: 1_000 }.freeze

    def initialize(user, now: Time.current)
      @user = user
      @now = now
    end

    def limit = MONTHLY_LIMITS.fetch(@user.plan.tier)

    def usage = @user.ai_usage_month == month ? @user.ai_usage_count : 0

    def remaining = [ limit - usage, 0 ].max

    def exceeded? = remaining.zero?

    # Claims one generation. Returns nil when the allowance covered it, or the
    # user-facing message when this month's limit is already spent.
    def reserve
      exceeded = false
      @user.with_lock do
        if usage >= limit
          exceeded = true
        elsif @user.ai_usage_month == month
          @user.increment!(:ai_usage_count)
        else
          @user.update_columns(ai_usage_month: month, ai_usage_count: 1, updated_at: Time.current)
        end
      end
      EXCEEDED_MESSAGE if exceeded
    end

    private
      def month = @now.utc.strftime("%Y-%m")
  end
end
