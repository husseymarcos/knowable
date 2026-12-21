class RemoveStudyGuideMessages < ActiveRecord::Migration[8.1]
  def up
    execute "DELETE FROM messages WHERE study_guide_id IS NOT NULL"
    remove_check_constraint :messages, name: "messages_have_one_conversation"
    remove_reference :messages, :study_guide, foreign_key: true
    change_column_null :messages, :chat_id, false
  end

  def down
    change_column_null :messages, :chat_id, true
    add_reference :messages, :study_guide, foreign_key: true
    add_check_constraint :messages, "(study_guide_id IS NULL) != (chat_id IS NULL)", name: "messages_have_one_conversation"
  end
end
