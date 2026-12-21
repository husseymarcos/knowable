class AddLanguageToCourses < ActiveRecord::Migration[8.1]
  def change
    add_column :courses, :language, :string, default: "en", null: false
  end
end
