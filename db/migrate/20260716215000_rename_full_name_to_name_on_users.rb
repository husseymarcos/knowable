class RenameFullNameToNameOnUsers < ActiveRecord::Migration[8.1]
  def change
    rename_column :users, :full_name, :name
  end
end
