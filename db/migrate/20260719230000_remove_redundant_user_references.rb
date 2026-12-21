class RemoveRedundantUserReferences < ActiveRecord::Migration[8.1]
  def up
    remove_reference :messages, :user, foreign_key: true
    remove_reference :practice_attempts, :user, foreign_key: true
    remove_reference :practice_sets, :user, foreign_key: true
    remove_reference :study_sessions, :user, foreign_key: true
  end

  def down
    add_reference :study_sessions, :user, foreign_key: true
    add_reference :practice_sets, :user, foreign_key: true
    add_reference :practice_attempts, :user, foreign_key: true
    add_reference :messages, :user, foreign_key: true

    execute "UPDATE study_sessions SET user_id = (SELECT user_id FROM courses WHERE courses.id = study_sessions.course_id)"
    execute "UPDATE practice_sets SET user_id = (SELECT user_id FROM courses WHERE courses.id = practice_sets.course_id)"
    execute "UPDATE practice_attempts SET user_id = (SELECT user_id FROM practice_sets WHERE practice_sets.id = practice_attempts.practice_set_id)"
    execute "UPDATE messages SET user_id = (SELECT user_id FROM study_sessions WHERE study_sessions.id = messages.study_session_id)"

    change_column_null :study_sessions, :user_id, false
    change_column_null :practice_sets, :user_id, false
    change_column_null :practice_attempts, :user_id, false
    change_column_null :messages, :user_id, false
  end
end
