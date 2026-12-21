class ApplicationRecord < ActiveRecord::Base
  primary_abstract_class

  scope :reverse_chronologically, -> { order(created_at: :desc) }
end
