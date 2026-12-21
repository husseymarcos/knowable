class AddRetakeOfToExams < ActiveRecord::Migration[8.1]
  def change
    add_reference :exams, :retake_of, foreign_key: { to_table: :exams }, index: true
  end
end
