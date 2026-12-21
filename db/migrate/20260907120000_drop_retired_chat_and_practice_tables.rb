class DropRetiredChatAndPracticeTables < ActiveRecord::Migration[8.1]
  def change
    drop_table :practice_attempts
    drop_table :practice_sets
    drop_table :citations
    drop_table :messages
    drop_table :chats
  end
end
