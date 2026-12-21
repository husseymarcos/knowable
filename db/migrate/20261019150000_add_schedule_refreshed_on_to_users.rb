class AddScheduleRefreshedOnToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :schedule_refreshed_on, :date
  end
end
