class RemoveUnusedCitationFields < ActiveRecord::Migration[8.1]
  def change
    remove_column :citations, :snippet, :text, null: false
    remove_column :citations, :location_label, :string
  end
end
