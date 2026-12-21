class RemoveExams < ActiveRecord::Migration[8.1]
  def up
    drop_table :exams
  end

  def down
    create_table :exams do |t|
      t.references :course, null: false, foreign_key: true
      t.string :title, null: false
      t.date :date, null: false
      t.timestamps
    end

    add_index :exams, :date
  end
end
