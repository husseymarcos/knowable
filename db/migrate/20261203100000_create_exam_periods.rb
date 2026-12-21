class CreateExamPeriods < ActiveRecord::Migration[8.1]
  def change
    create_table :exam_periods do |t|
      t.references :user, null: false, foreign_key: true
      t.date :starts_on, null: false
      t.date :ends_on, null: false
      t.date :break_ends_on, null: false
      t.integer :daily_minutes, null: false, default: 120
      t.json :paused_course_ids, null: false, default: []

      t.timestamps
    end

    add_index :exam_periods, [ :user_id, :break_ends_on ]
  end
end
