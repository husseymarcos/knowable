class CreateExplainers < ActiveRecord::Migration[8.1]
  def change
    create_table :explainers do |t|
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
