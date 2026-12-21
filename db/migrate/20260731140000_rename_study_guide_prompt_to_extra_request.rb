class RenameStudyGuidePromptToExtraRequest < ActiveRecord::Migration[8.1]
  def change
    rename_column :study_guides, :prompt, :extra_request
  end
end
