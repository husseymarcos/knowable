class DropExplainers < ActiveRecord::Migration[8.1]
  # The explainer feature never had a route, so the table only ever held nothing.
  def change
    drop_table :explainers do |t|
      t.references :course, null: false, foreign_key: true
      t.string :title
      t.string :topic, null: false
      t.json :scenes, null: false, default: []
      t.string :status, null: false, default: "pending"
      t.text :error_message
      t.timestamps
    end
  end
end
