class CreateChats < ActiveRecord::Migration[8.1]
  def change
    create_table :chats do |t|
      t.references :course, null: false, foreign_key: true
      t.string :title
      t.timestamps
    end

    change_column_null :messages, :study_guide_id, true
    add_reference :messages, :chat, foreign_key: true
    add_check_constraint :messages, "(study_guide_id IS NULL) != (chat_id IS NULL)", name: "messages_have_one_conversation"
  end
end
