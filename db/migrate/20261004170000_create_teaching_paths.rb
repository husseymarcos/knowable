class CreateTeachingPaths < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :study_minutes, :integer, default: 30, null: false
    add_column :users, :study_days, :json, default: [1, 2, 3, 4, 5], null: false
    add_column :users, :study_timezone, :string, default: "UTC", null: false
    create_table :learning_paths do |t|
      t.references :course, null: false, foreign_key: true, index: { unique: true }
      t.json :material_ids, default: [], null: false
      t.json :milestones, default: [], null: false
      t.string :status, default: "pending", null: false
      t.text :error_message
      t.text :source_notes
      t.string :topic
      t.timestamps
    end
    create_table :study_sessions do |t|
      t.references :learning_path, null: false, foreign_key: true
      t.integer :position, null: false
      t.string :topic, null: false
      t.string :purpose, default: "learn", null: false
      t.integer :minutes, default: 15, null: false
      t.date :scheduled_on
      t.datetime :completed_at
      t.json :schedule_history, default: [], null: false
      t.timestamps
    end
  end
end
