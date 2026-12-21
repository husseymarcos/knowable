class AddFinalExamIdsToExamPeriods < ActiveRecord::Migration[8.1]
  def change
    add_column :exam_periods, :final_exam_ids, :json, null: false, default: []
  end
end
