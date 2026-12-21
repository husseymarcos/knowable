class AddColorToCourses < ActiveRecord::Migration[8.1]
  def change
    add_column :courses, :color, :string
  end
end
