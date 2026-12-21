class RenameStudyGuidesToSummaries < ActiveRecord::Migration[8.1]
  def change
    rename_table :study_guides, :summaries
  end
end
