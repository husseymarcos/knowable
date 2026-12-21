class LearningRecord < ApplicationRecord
  belongs_to :course
  belongs_to :attempt, optional: true
  validates :kind, inclusion: { in: %w[demonstrated needs_practice reported correction] }
  validates :insight, presence: true, length: { maximum: 2000 }
  scope :active, -> { where(superseded_at: nil) }
end
