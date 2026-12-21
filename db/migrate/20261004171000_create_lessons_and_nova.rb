class CreateLessonsAndNova < ActiveRecord::Migration[8.1]
  def change
    create_table :lessons do |t|
      t.references :study_session, null: false, foreign_key: true, index: { unique: true }
      t.string :title, null: false
      t.string :status, default: "pending", null: false
      t.text :error_message
      t.text :source_notes
      t.text :reference_html
      t.timestamps
    end
    create_table :lesson_revisions do |t|
      t.references :lesson, null: false, foreign_key: true
      t.text :html, null: false
      t.json :exercises, default: [], null: false
      t.string :reason
      t.timestamps
    end
    add_reference :lessons, :current_revision, foreign_key: { to_table: :lesson_revisions }
    create_table :nova_messages do |t|
      t.references :lesson, null: false, foreign_key: true
      t.references :base_revision, null: false, foreign_key: { to_table: :lesson_revisions }
      t.text :request_text, null: false
      t.text :selected_text
      t.integer :section_index
      t.text :answer
      t.string :status, default: "pending", null: false
      t.text :error_message
      t.timestamps
    end
  end
end
