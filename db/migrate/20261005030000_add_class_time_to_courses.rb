class AddClassTimeToCourses < ActiveRecord::Migration[8.1]
  def change
    add_column :courses, :class_time, :string
  end
end
