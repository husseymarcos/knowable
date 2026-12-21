class AddTeachingPreferencesAndSharing < ActiveRecord::Migration[8.1]
  def change
    add_column :courses, :teaching_notes, :text
    add_column :lessons, :share_token, :string
    add_index :lessons, :share_token, unique: true
    add_column :lessons, :shared_at, :datetime
  end
end
