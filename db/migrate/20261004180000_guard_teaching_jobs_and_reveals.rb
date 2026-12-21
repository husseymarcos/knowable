class GuardTeachingJobsAndReveals < ActiveRecord::Migration[8.1]
  def change
    %i[learning_paths lessons nova_messages attempts coursework_updates].each do |table|
      add_column table, :generation_token, :string
    end
    create_table :exercise_reveals do |t|
      t.references :lesson, null: false, foreign_key: true
      t.string :exercise_digest, null: false
      t.timestamps
      t.index [:lesson_id, :exercise_digest], unique: true
    end
  end
end
