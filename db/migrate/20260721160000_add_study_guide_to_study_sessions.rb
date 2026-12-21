class AddStudyGuideToStudySessions < ActiveRecord::Migration[8.1]
  def change
    add_reference :study_sessions, :study_guide, foreign_key: true, index: { unique: true }
  end
end
