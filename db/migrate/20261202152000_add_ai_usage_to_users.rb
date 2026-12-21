class AddAiUsageToUsers < ActiveRecord::Migration[8.1]
  def up
    # Schema-loaded databases already have these columns. Older databases never
    # received them through a migration.
    add_column :users, :ai_usage_count, :integer, default: 0, null: false, if_not_exists: true
    add_column :users, :ai_usage_month, :string, if_not_exists: true
  end

  def down
    raise ActiveRecord::IrreversibleMigration, "These columns may predate this migration and contain usage data."
  end
end
