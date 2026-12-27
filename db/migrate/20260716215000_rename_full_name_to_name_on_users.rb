class RenameFullNameToNameOnUsers < ActiveRecord::Migration[8.1]
  # CreateKnowable already created the column as `name`, so a from-scratch
  # replay has no `full_name` to rename. Guard both directions on the shape
  # actually present so replay and rollback stay consistent.
  def up
    if column_exists?(:users, :full_name) && !column_exists?(:users, :name)
      rename_column :users, :full_name, :name
    end
  end

  def down
    if column_exists?(:users, :name) && !column_exists?(:users, :full_name)
      rename_column :users, :name, :full_name
    end
  end
end
