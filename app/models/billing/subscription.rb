module Billing
  # Maps the existing pay_subscriptions table; see Billing::Customer for why
  # the pay-prefixed name and disabled STI inheritance are deliberate.
  class Subscription < ApplicationRecord
    self.table_name = "pay_subscriptions"
    self.inheritance_column = :_type_disabled

    # Lemon Squeezy spellings the pay gem translated when syncing.
    STATUSES = { "on_trial" => "trialing", "cancelled" => "canceled" }.freeze
    NAME = "Pro"

    belongs_to :customer, class_name: "Billing::Customer", foreign_key: :customer_id, touch: true, inverse_of: :subscriptions

    scope :for_name, ->(name) { where(name: name) }
    scope :on_trial, -> { where(status: [ "trialing", "active" ]).where("trial_ends_at > ?", Time.current) }
    scope :canceled, -> { where.not(ends_at: nil) }
    scope :on_grace_period, -> { where("#{table_name}.ends_at IS NOT NULL AND #{table_name}.ends_at > ?", Time.current) }
    scope :not_ended, -> { where("#{table_name}.ends_at IS NULL OR #{table_name}.ends_at > ?", Time.current) }
    scope :pause_not_started, -> { where("pause_starts_at IS NULL OR pause_starts_at > ?", Time.current) }
    scope :active, -> { where(status: "active").pause_not_started.not_ended.or(on_trial) }

    validates :name, :processor_id, :processor_plan, :status, presence: true
    validates :quantity, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 0 }

    def self.status_for(status, ends_at)
      mapped = STATUSES.fetch(status, status)
      (mapped == "canceled" && ends_at&.future?) ? "active" : mapped
    end

    # Upserts the row for a Lemon Squeezy subscription webhook event.
    # Returns nil (and logs) when the event cannot be tied to a customer,
    # mirroring the pay gem's silent skip.
    def self.sync_from_webhook(event)
      data = event["data"] || {}
      attributes = data["attributes"] || {}
      processor_id = data["id"].to_s
      existing = find_by(processor_id: processor_id)
      customer = resolve_customer(existing, attributes, data, event)
      unless customer
        Rails.logger.warn("[billing] subscription webhook #{processor_id} matched no customer")
        return nil
      end
      ends_at = parse_time(attributes["ends_at"])
      item = attributes["first_subscription_item"] || {}
      plan = item["price_id"] || attributes["variant_id"] || existing&.processor_plan || "unknown"
      attrs = {
        current_period_end: parse_time(attributes["renews_at"]),
        ends_at: ends_at,
        pause_resumes_at: parse_time(attributes.dig("pause", "resumes_at")),
        status: status_for(attributes["status"], ends_at),
        processor_plan: plan.to_s,
        quantity: item["quantity"] || existing&.quantity || 1,
        created_at: parse_time(attributes["created_at"]),
        updated_at: parse_time(attributes["updated_at"])
      }
      case attributes["status"]
      when "on_trial"
        attrs[:trial_ends_at] = parse_time(attributes["trial_ends_at"])
      when "active", "past_due"
        attrs[:trial_ends_at] = nil
        attrs[:pause_resumes_at] = nil
        attrs[:ends_at] = nil
      end

      if existing
        existing.with_lock { existing.update!(attrs) }
        existing
      else
        create!(attrs.merge(customer: customer, name: NAME, processor_id: processor_id))
      end
    end

    def self.resolve_customer(existing, attributes, data, event)
      return existing.customer if existing

      ls_customer_id = attributes["customer_id"] || data.dig("relationships", "customer", "data", "id")
      if ls_customer_id.present?
        customer = Customer.find_by(processor: "lemon_squeezy", processor_id: ls_customer_id.to_s)
        return customer if customer
      end

      owner = owner_from_passthrough(event.dig("meta", "custom_data", "passthrough"))
      return nil unless owner

      customer = Customer.find_or_create_by!(owner: owner, processor: "lemon_squeezy") { |record| record.default = true }
      customer.update!(processor_id: ls_customer_id.to_s) if ls_customer_id.present? && customer.processor_id.blank?
      customer
    end

    def self.owner_from_passthrough(passthrough)
      return nil if passthrough.blank?

      owner = GlobalID::Locator.locate_signed(passthrough.to_s)
      owner if owner.is_a?(User)
    rescue StandardError
      nil
    end

    def self.parse_time(value)
      value.present? ? Time.parse(value.to_s) : nil
    rescue ArgumentError
      nil
    end

    def portal_url
      LemonSqueezy.subscription_portal_url(processor_id)
    end

    def canceled?
      ends_at?
    end

    def ended?
      ends_at? && ends_at <= Time.current
    end

    def on_grace_period?
      ends_at? && ends_at > Time.current
    end

    def on_trial?
      !ended? && trial_ends_at? && trial_ends_at > Time.current
    end

    def active?
      [ "trialing", "active" ].include?(status) && (!(canceled? || paused?) || on_trial? || on_grace_period?)
    end

    def paused?
      status == "paused" || (pause_starts_at? && pause_starts_at <= Time.current)
    end
  end
end
