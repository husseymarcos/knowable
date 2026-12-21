class WeeklyRecapJob < ApplicationJob
  def perform
    User.deliver_weekly_recaps
  end
end
