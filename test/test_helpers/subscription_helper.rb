module SubscriptionHelper
  def upgrade_user(user)
    subscription_for(user, status: :active)
  end

  def subscription_for(user, status:, ends_at: nil, pause_starts_at: nil, trial_ends_at: nil)
    customer = Billing::Customer.find_or_create_by!(owner: user, processor: :lemon_squeezy) do |record|
      record.default = true
    end
    Billing::Subscription.create!(
      customer: customer,
      processor_id: "sub_#{SecureRandom.hex(8)}",
      processor_plan: "plan_pro",
      name: "Pro",
      status: status,
      quantity: 1,
      ends_at: ends_at,
      pause_starts_at: pause_starts_at,
      trial_ends_at: trial_ends_at
    )
  end
end
