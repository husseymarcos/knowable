class ReplaceCourseCoverWithEmoji < ActiveRecord::Migration[8.1]
  def change
    add_column :courses, :emoji, :string, null: false, default: "📚"
    remove_column :courses, :cover, :string, null: false, default: "workspace"
  end
end
