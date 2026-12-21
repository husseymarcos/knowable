class Session < ApplicationRecord
  belongs_to :user
  has_many :push_subscriptions, dependent: :destroy

  LIFETIME = 30.days

  scope :active, -> { where(created_at: LIFETIME.ago..) }
end
