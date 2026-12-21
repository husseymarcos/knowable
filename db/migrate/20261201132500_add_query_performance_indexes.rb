class AddQueryPerformanceIndexes < ActiveRecord::Migration[8.1]
  def change
    add_index :courses, [ :user_id, :created_at ]

    add_index :study_sessions, [ :learning_path_id, :scheduled_on, :position, :id ],
      name: "index_study_sessions_on_path_scheduled_position_id"
    add_index :study_sessions, [ :learning_path_id, :completed_at, :scheduled_on, :position, :id ],
      name: "index_study_sessions_on_path_completed_scheduled"
    add_index :study_sessions, [ :learning_path_id, :position, :purpose ],
      name: "index_study_sessions_on_path_position_purpose"

    add_index :exams, [ :course_id, :date ]

    add_index :materials, [ :course_id, :created_at ]
    add_index :materials, [ :course_id, :status ]

    add_index :summaries, [ :course_id, :created_at ]
    add_index :summaries, [ :course_id, :status ]

    add_index :material_chunks, [ :course_id, :material_id, :page, :position ],
      name: "index_material_chunks_on_course_material_page_position"

    add_index :coursework_updates, [ :learning_path_id, :applied_at, :status ],
      name: "index_coursework_updates_on_path_applied_status"

    add_index :learning_records, [ :course_id, :superseded_at ]

    add_index :sessions, :created_at

    add_index :users, :weekly_recap_enabled,
      where: "weekly_recap_enabled = TRUE AND email_confirmed_at IS NOT NULL",
      name: "index_users_on_weekly_recap_subscribers"
  end
end
