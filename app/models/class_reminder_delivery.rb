class ClassReminderDelivery < ApplicationRecord
  extend ReminderDeliveryClaimable

  belongs_to :push_subscription
  belongs_to :course
end
