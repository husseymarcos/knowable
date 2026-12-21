class AddFollowUpToAttempts < ActiveRecord::Migration[8.1]
  def change
    add_column :attempts, :follow_up, :json, default: {}, null: false
    add_reference :attempts, :previous_attempt, foreign_key: { to_table: :attempts }
  end
end
