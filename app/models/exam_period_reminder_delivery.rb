class ExamPeriodReminderDelivery < ApplicationRecord
  extend ReminderDeliveryClaimable

  KINDS = ExamPeriod::Reminder::KINDS

  belongs_to :push_subscription

  validates :kind, inclusion: { in: KINDS }
  validates :remind_on, presence: true
end
