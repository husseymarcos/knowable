class AddGenerationTokens < ActiveRecord::Migration[8.1]
  # Summaries and materials now share the teaching lifecycle's claim token, so a
  # superseded run cannot publish over the one that replaced it.
  def change
    add_column :summaries, :generation_token, :string
    add_column :materials, :generation_token, :string
  end
end
