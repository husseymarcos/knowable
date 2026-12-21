class AddPresentationToLearningPaths < ActiveRecord::Migration[8.1]
  def change
    add_column :learning_paths, :presentation_html, :text
  end
end
