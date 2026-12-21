class AddClassDaysToCourses < ActiveRecord::Migration[8.1]
  def change
    add_column :courses, :class_days, :json, default: [], null: false
  end
end
