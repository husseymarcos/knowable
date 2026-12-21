class AddPageToMaterialChunks < ActiveRecord::Migration[8.1]
  def change
    add_column :material_chunks, :page, :integer
  end
end
