class CreateExamPeriodReminderDeliveries < ActiveRecord::Migration[8.1]
  def change
    create_table :exam_period_reminder_deliveries do |t|
      t.references :push_subscription, null: false, foreign_key: true
      t.string :kind, null: false
      t.date :remind_on, null: false

      t.timestamps
    end

    add_index :exam_period_reminder_deliveries,
      [ :push_subscription_id, :kind, :remind_on ],
      unique: true,
      name: "index_exam_period_reminder_deliveries_once"
  end
end
