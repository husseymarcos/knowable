class AddTopicPriority < ActiveRecord::Migration[8.1]
  def change
    add_column :learning_paths, :priority_position, :integer
  end
end
