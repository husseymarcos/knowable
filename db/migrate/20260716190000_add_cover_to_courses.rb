class AddCoverToCourses < ActiveRecord::Migration[8.1]
  def change
    add_column :courses, :cover, :string, null: false, default: "graph"
  end
end
