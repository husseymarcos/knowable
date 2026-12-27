module Billing
  # Maps the existing pay_customers table. The pay-prefixed table name and
  # the legacy STI `type` values ("Pay::LemonSqueezy::Customer") stay as
  # stored data; inheritance is disabled so those values are plain data.
  class Customer < ApplicationRecord
    self.table_name = "pay_customers"
    self.inheritance_column = :_type_disabled

    belongs_to :owner, polymorphic: true
    has_many :subscriptions, class_name: "Billing::Subscription", foreign_key: :customer_id,
             dependent: :destroy, inverse_of: :customer

    validates :processor, presence: true
  end
end
