class AddAutomaticToCourseworkUpdates < ActiveRecord::Migration[8.1]
  def change
    add_column :coursework_updates, :automatic, :boolean, default: false, null: false
  end
end
