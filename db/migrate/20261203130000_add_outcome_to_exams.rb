class AddOutcomeToExams < ActiveRecord::Migration[8.1]
  def change
    add_column :exams, :outcome, :string
    add_column :exams, :check_in_dismissed_at, :datetime
  end
end
