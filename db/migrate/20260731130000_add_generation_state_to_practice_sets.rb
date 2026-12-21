class AddGenerationStateToPracticeSets < ActiveRecord::Migration[8.1]
  def change
    add_column :practice_sets, :concept, :text
    add_column :practice_sets, :error_message, :text
    add_column :practice_sets, :question_count, :integer, default: 5, null: false
    add_column :practice_sets, :status, :string, default: "ready", null: false
    change_column_default :practice_sets, :status, from: "ready", to: "pending"
  end
end
