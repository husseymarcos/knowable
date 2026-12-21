class SaveGeneratedDocumentLanguage < ActiveRecord::Migration[8.1]
  def change
    add_column :lessons, :language, :string
    add_column :summaries, :language, :string
  end
end
