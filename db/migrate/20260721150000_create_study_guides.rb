class CreateStudyGuides < ActiveRecord::Migration[8.1]
  def change
    create_table :study_guides do |t|
      t.references :course, null: false, foreign_key: true
      t.string :title
      t.string :prompt, null: false, default: ""
      t.json :content, null: false, default: {}
      t.string :status, null: false, default: "pending"
      t.text :error_message
      t.timestamps
    end
  end
end
