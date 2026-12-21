class CreateLearningEvidence < ActiveRecord::Migration[8.1]
  def change
    create_table :attempts do |t|
      t.references :lesson, null: false, foreign_key: true
      t.references :lesson_revision, null: false, foreign_key: true
      t.integer :exercise_index, null: false
      t.text :response_text, null: false
      t.boolean :revealed, default: false, null: false
      t.string :submission_token, null: false, index: { unique: true }
      t.text :feedback
      t.string :outcome
      t.string :status, default: "pending", null: false
      t.text :error_message
      t.timestamps
    end
    create_table :learning_records do |t|
      t.references :course, null: false, foreign_key: true
      t.references :attempt, foreign_key: true, index: { unique: true }
      t.string :kind, null: false
      t.text :insight, null: false
      t.datetime :superseded_at
      t.timestamps
    end
  end
end
