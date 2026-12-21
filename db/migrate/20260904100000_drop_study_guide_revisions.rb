class DropStudyGuideRevisions < ActiveRecord::Migration[8.1]
  def up
    drop_table :study_guide_revisions if table_exists?(:study_guide_revisions)
  end

  def down
    create_table :study_guide_revisions do |t|
      t.datetime "applied_at"
      t.json "content", default: {}, null: false
      t.text "instruction", null: false
      t.integer "study_guide_id", null: false
      t.index [ "study_guide_id" ], name: "index_study_guide_revisions_on_study_guide_id"
    end
    add_foreign_key "study_guide_revisions", "study_guides"
  end
end
