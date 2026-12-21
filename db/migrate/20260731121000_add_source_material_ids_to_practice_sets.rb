class AddSourceMaterialIdsToPracticeSets < ActiveRecord::Migration[8.1]
  def change
    add_column :practice_sets, :source_material_ids, :json, null: false, default: []
  end
end
