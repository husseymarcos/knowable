class AddStyleToPracticeSets < ActiveRecord::Migration[8.1]
  def change
    add_column :practice_sets, :style, :string, null: false, default: "mixed"
  end
end
