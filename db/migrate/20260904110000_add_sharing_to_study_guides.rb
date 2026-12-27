class AddSharingToStudyGuides < ActiveRecord::Migration[8.1]
  # The StudyGuide model was later renamed to Summary and removed, so replay
  # cannot reference it. Use a migration-local model like
  # NormalizeStudyGuideContent does.
  class StudyGuide < ActiveRecord::Base
  end

  def up
    add_column :study_guides, :share_token, :string
    add_column :study_guides, :shared_at, :datetime
    add_index :study_guides, :share_token, unique: true

    StudyGuide.reset_column_information
    StudyGuide.find_each { |guide| guide.update_columns(share_token: SecureRandom.base58(24)) }
  end

  def down
    remove_index :study_guides, :share_token
    remove_column :study_guides, :shared_at
    remove_column :study_guides, :share_token
  end
end
