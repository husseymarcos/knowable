class CreateClassReminderDeliveries < ActiveRecord::Migration[8.1]
  def change
    create_table :class_reminder_deliveries do |t|
      t.references :push_subscription, null: false, foreign_key: true
      t.references :course, null: false, foreign_key: true
      t.datetime :starts_at, null: false
      t.timestamps
    end

    add_index :class_reminder_deliveries,
      [ :push_subscription_id, :course_id, :starts_at ],
      unique: true,
      name: "index_class_reminder_deliveries_on_subscription_course_start"
  end
end
