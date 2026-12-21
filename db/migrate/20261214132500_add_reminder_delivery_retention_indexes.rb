class AddReminderDeliveryRetentionIndexes < ActiveRecord::Migration[8.1]
  def change
    add_index :class_reminder_deliveries, :starts_at
    add_index :exam_period_reminder_deliveries, :remind_on
  end
end
