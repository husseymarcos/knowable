class CreateCourseworkUpdates < ActiveRecord::Migration[8.1]
  def change
    add_column :learning_paths, :resources, :json, default: [], null: false
    create_table :coursework_updates do |t|
      t.references :learning_path, null: false, foreign_key: true
      t.json :material_ids, default: [], null: false
      t.json :milestones, default: [], null: false
      t.text :source_notes
      t.string :status, default: "pending", null: false
      t.text :error_message
      t.datetime :applied_at
      t.timestamps
    end
  end
end
