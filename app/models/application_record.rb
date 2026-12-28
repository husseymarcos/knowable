class ApplicationRecord < ActiveRecord::Base
  primary_abstract_class

  scope :reverse_chronologically, -> { order(created_at: :desc) }

  def self.cast_updated_at(value)
    return if value.blank?

    type_for_attribute(:updated_at).cast(value)
  end
end
