class AddSourceMaterialIdsToStudyGuides < ActiveRecord::Migration[8.1]
  def change
    add_column :study_guides, :source_material_ids, :json, null: false, default: []
  end
end
