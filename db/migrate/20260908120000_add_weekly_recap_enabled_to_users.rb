class AddWeeklyRecapEnabledToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :weekly_recap_enabled, :boolean, default: false, null: false
  end
end
