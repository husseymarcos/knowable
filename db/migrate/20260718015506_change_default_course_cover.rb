class ChangeDefaultCourseCover < ActiveRecord::Migration[8.1]
  def up
    change_column_default :courses, :cover, from: "graph", to: "workspace"
    execute "UPDATE courses SET cover = 'workspace' WHERE cover IN ('graph', 'circles', 'orbits', 'code')"
  end

  def down
    change_column_default :courses, :cover, from: "workspace", to: "graph"
  end
end
