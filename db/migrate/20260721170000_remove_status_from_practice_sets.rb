class RemoveStatusFromPracticeSets < ActiveRecord::Migration[8.1]
  def change
    remove_column :practice_sets, :status, :string
  end
end
