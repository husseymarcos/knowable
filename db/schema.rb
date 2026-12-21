# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_14_132500) do
  create_table "active_storage_attachments", force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.string "service_name", null: false
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "attempts", force: :cascade do |t|
    t.integer "lesson_id", null: false
    t.integer "lesson_revision_id", null: false
    t.integer "exercise_index", null: false
    t.text "response_text", null: false
    t.boolean "revealed", default: false, null: false
    t.string "submission_token", null: false
    t.text "feedback"
    t.string "outcome"
    t.string "status", default: "pending", null: false
    t.text "error_message"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "generation_token"
    t.json "follow_up", default: {}, null: false
    t.integer "previous_attempt_id"
    t.index ["lesson_id"], name: "index_attempts_on_lesson_id"
    t.index ["lesson_revision_id"], name: "index_attempts_on_lesson_revision_id"
    t.index ["previous_attempt_id"], name: "index_attempts_on_previous_attempt_id"
    t.index ["submission_token"], name: "index_attempts_on_submission_token", unique: true
  end

# Could not dump table "chunk_embeddings_vector_chunks00" because of following StandardError
#   Unknown type '' for column 'rowid'


  create_table "class_reminder_deliveries", force: :cascade do |t|
    t.integer "push_subscription_id", null: false
    t.integer "course_id", null: false
    t.datetime "starts_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["course_id"], name: "index_class_reminder_deliveries_on_course_id"
    t.index ["push_subscription_id", "course_id", "starts_at"], name: "index_class_reminder_deliveries_on_subscription_course_start", unique: true
    t.index ["push_subscription_id"], name: "index_class_reminder_deliveries_on_push_subscription_id"
    t.index ["starts_at"], name: "index_class_reminder_deliveries_on_starts_at"
  end

  create_table "courses", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "name", null: false
    t.text "description"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "teaching_notes"
    t.json "class_days", default: [], null: false
    t.string "class_time"
    t.string "emoji", default: "📚", null: false
    t.boolean "remote", default: false, null: false
    t.string "meeting_url"
    t.string "language", default: "en", null: false
    t.string "color"
    t.index ["user_id", "created_at"], name: "index_courses_on_user_id_and_created_at"
    t.index ["user_id"], name: "index_courses_on_user_id"
  end

  create_table "coursework_updates", force: :cascade do |t|
    t.integer "learning_path_id", null: false
    t.json "material_ids", default: [], null: false
    t.json "milestones", default: [], null: false
    t.text "source_notes"
    t.string "status", default: "pending", null: false
    t.text "error_message"
    t.datetime "applied_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "generation_token"
    t.boolean "automatic", default: false, null: false
    t.json "source_references", default: [], null: false
    t.index ["learning_path_id", "applied_at", "status"], name: "index_coursework_updates_on_path_applied_status"
    t.index ["learning_path_id"], name: "index_coursework_updates_on_learning_path_id"
  end

  create_table "dismissals", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "course_id", null: false
    t.string "kind", null: false
    t.date "resumes_on", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["course_id"], name: "index_dismissals_on_course_id"
    t.index ["user_id", "course_id", "kind"], name: "index_dismissals_on_user_id_and_course_id_and_kind", unique: true
    t.index ["user_id"], name: "index_dismissals_on_user_id"
  end

  create_table "exam_period_reminder_deliveries", force: :cascade do |t|
    t.integer "push_subscription_id", null: false
    t.string "kind", null: false
    t.date "remind_on", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["push_subscription_id", "kind", "remind_on"], name: "index_exam_period_reminder_deliveries_once", unique: true
    t.index ["push_subscription_id"], name: "index_exam_period_reminder_deliveries_on_push_subscription_id"
    t.index ["remind_on"], name: "index_exam_period_reminder_deliveries_on_remind_on"
  end

  create_table "exam_periods", force: :cascade do |t|
    t.integer "user_id", null: false
    t.date "starts_on", null: false
    t.date "ends_on", null: false
    t.date "break_ends_on", null: false
    t.integer "daily_minutes", default: 120, null: false
    t.json "paused_course_ids", default: [], null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.json "final_exam_ids", default: [], null: false
    t.index ["user_id", "break_ends_on"], name: "index_exam_periods_on_user_id_and_break_ends_on"
    t.index ["user_id"], name: "index_exam_periods_on_user_id"
  end

  create_table "exams", force: :cascade do |t|
    t.integer "course_id", null: false
    t.string "title", null: false
    t.date "date", null: false
    t.text "topics"
    t.json "positions", default: [], null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "outcome"
    t.datetime "check_in_dismissed_at"
    t.integer "retake_of_id"
    t.index ["course_id", "date"], name: "index_exams_on_course_id_and_date"
    t.index ["course_id"], name: "index_exams_on_course_id"
    t.index ["retake_of_id"], name: "index_exams_on_retake_of_id"
  end

  create_table "exercise_reveals", force: :cascade do |t|
    t.integer "lesson_id", null: false
    t.string "exercise_digest", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["lesson_id", "exercise_digest"], name: "index_exercise_reveals_on_lesson_id_and_exercise_digest", unique: true
    t.index ["lesson_id"], name: "index_exercise_reveals_on_lesson_id"
  end

  create_table "learning_paths", force: :cascade do |t|
    t.integer "course_id", null: false
    t.json "material_ids", default: [], null: false
    t.json "milestones", default: [], null: false
    t.string "status", default: "pending", null: false
    t.text "error_message"
    t.text "source_notes"
    t.string "topic"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.json "resources", default: [], null: false
    t.string "generation_token"
    t.integer "priority_position"
    t.text "presentation_html"
    t.json "source_references", default: [], null: false
    t.index ["course_id"], name: "index_learning_paths_on_course_id", unique: true
  end

  create_table "learning_records", force: :cascade do |t|
    t.integer "course_id", null: false
    t.integer "attempt_id"
    t.string "kind", null: false
    t.text "insight", null: false
    t.datetime "superseded_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["attempt_id"], name: "index_learning_records_on_attempt_id", unique: true
    t.index ["course_id", "superseded_at"], name: "index_learning_records_on_course_id_and_superseded_at"
    t.index ["course_id"], name: "index_learning_records_on_course_id"
  end

  create_table "lesson_revisions", force: :cascade do |t|
    t.integer "lesson_id", null: false
    t.text "html", null: false
    t.json "exercises", default: [], null: false
    t.string "reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "previous_revision_id"
    t.index ["lesson_id"], name: "index_lesson_revisions_on_lesson_id"
    t.index ["previous_revision_id"], name: "index_lesson_revisions_on_previous_revision_id"
  end

  create_table "lessons", force: :cascade do |t|
    t.integer "study_session_id", null: false
    t.string "title", null: false
    t.string "status", default: "pending", null: false
    t.text "error_message"
    t.text "source_notes"
    t.text "reference_html"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "current_revision_id"
    t.string "share_token"
    t.datetime "shared_at"
    t.string "generation_token"
    t.string "language"
    t.json "activity_payload"
    t.string "activity_status", default: "skipped", null: false
    t.string "activity_error"
    t.json "source_references", default: [], null: false
    t.index ["current_revision_id"], name: "index_lessons_on_current_revision_id"
    t.index ["share_token"], name: "index_lessons_on_share_token", unique: true
    t.index ["study_session_id"], name: "index_lessons_on_study_session_id", unique: true
  end

  create_table "magic_links", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "token_digest", null: false
    t.datetime "expires_at", null: false
    t.datetime "used_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["token_digest"], name: "index_magic_links_on_token_digest", unique: true
    t.index ["user_id"], name: "index_magic_links_on_user_id"
  end

  create_table "material_chunks", force: :cascade do |t|
    t.integer "material_id", null: false
    t.integer "course_id", null: false
    t.text "content", null: false
    t.integer "position", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "page"
    t.index ["course_id", "material_id", "page", "position"], name: "index_material_chunks_on_course_material_page_position"
    t.index ["course_id"], name: "index_material_chunks_on_course_id"
    t.index ["material_id"], name: "index_material_chunks_on_material_id"
  end

  create_table "materials", force: :cascade do |t|
    t.integer "course_id", null: false
    t.string "status", default: "pending", null: false
    t.text "error_message"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "generation_token"
    t.index ["course_id", "created_at"], name: "index_materials_on_course_id_and_created_at"
    t.index ["course_id", "status"], name: "index_materials_on_course_id_and_status"
    t.index ["course_id"], name: "index_materials_on_course_id"
  end

  create_table "nova_messages", force: :cascade do |t|
    t.integer "lesson_id", null: false
    t.integer "base_revision_id", null: false
    t.text "request_text", null: false
    t.text "selected_text"
    t.integer "section_index"
    t.text "answer"
    t.string "status", default: "pending", null: false
    t.text "error_message"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "generation_token"
    t.json "activity_payload"
    t.string "mode", default: "text", null: false
    t.index ["base_revision_id"], name: "index_nova_messages_on_base_revision_id"
    t.index ["lesson_id"], name: "index_nova_messages_on_lesson_id"
  end

  create_table "pay_charges", force: :cascade do |t|
    t.bigint "customer_id", null: false
    t.bigint "subscription_id"
    t.string "processor_id", null: false
    t.integer "amount", null: false
    t.string "currency"
    t.integer "application_fee_amount"
    t.integer "amount_refunded"
    t.json "metadata"
    t.json "data"
    t.string "stripe_account"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "type"
    t.json "object"
    t.index ["customer_id", "processor_id"], name: "index_pay_charges_on_customer_id_and_processor_id", unique: true
    t.index ["subscription_id"], name: "index_pay_charges_on_subscription_id"
  end

  create_table "pay_customers", force: :cascade do |t|
    t.string "owner_type"
    t.bigint "owner_id"
    t.string "processor", null: false
    t.string "processor_id"
    t.boolean "default"
    t.json "data"
    t.string "stripe_account"
    t.datetime "deleted_at", precision: nil
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "type"
    t.json "object"
    t.index ["owner_type", "owner_id", "deleted_at"], name: "pay_customer_owner_index", unique: true
    t.index ["processor", "processor_id"], name: "index_pay_customers_on_processor_and_processor_id", unique: true
  end

  create_table "pay_merchants", force: :cascade do |t|
    t.string "owner_type"
    t.bigint "owner_id"
    t.string "processor", null: false
    t.string "processor_id"
    t.boolean "default"
    t.json "data"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "type"
    t.index ["owner_type", "owner_id", "processor"], name: "index_pay_merchants_on_owner_type_and_owner_id_and_processor"
  end

  create_table "pay_payment_methods", force: :cascade do |t|
    t.bigint "customer_id", null: false
    t.string "processor_id", null: false
    t.boolean "default"
    t.string "payment_method_type"
    t.json "data"
    t.string "stripe_account"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "type"
    t.index ["customer_id", "processor_id"], name: "index_pay_payment_methods_on_customer_id_and_processor_id", unique: true
  end

  create_table "pay_subscriptions", force: :cascade do |t|
    t.bigint "customer_id", null: false
    t.string "name", null: false
    t.string "processor_id", null: false
    t.string "processor_plan", null: false
    t.integer "quantity", default: 1, null: false
    t.string "status", null: false
    t.datetime "current_period_start", precision: nil
    t.datetime "current_period_end", precision: nil
    t.datetime "trial_ends_at", precision: nil
    t.datetime "ends_at", precision: nil
    t.boolean "metered"
    t.string "pause_behavior"
    t.datetime "pause_starts_at", precision: nil
    t.datetime "pause_resumes_at", precision: nil
    t.decimal "application_fee_percent", precision: 8, scale: 2
    t.json "metadata"
    t.json "data"
    t.string "stripe_account"
    t.string "payment_method_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "type"
    t.json "object"
    t.index ["customer_id", "processor_id"], name: "index_pay_subscriptions_on_customer_id_and_processor_id", unique: true
    t.index ["metered"], name: "index_pay_subscriptions_on_metered"
    t.index ["pause_starts_at"], name: "index_pay_subscriptions_on_pause_starts_at"
  end

  create_table "pay_webhooks", force: :cascade do |t|
    t.string "processor"
    t.string "event_type"
    t.json "event"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "push_subscriptions", force: :cascade do |t|
    t.integer "session_id", null: false
    t.string "endpoint", null: false
    t.string "p256dh", null: false
    t.string "auth", null: false
    t.json "last_reminded_classes", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["endpoint"], name: "index_push_subscriptions_on_endpoint", unique: true
    t.index ["session_id"], name: "index_push_subscriptions_on_session_id"
  end

  create_table "sessions", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "ip_address"
    t.string "user_agent"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_at"], name: "index_sessions_on_created_at"
    t.index ["user_id"], name: "index_sessions_on_user_id"
  end

  create_table "study_sessions", force: :cascade do |t|
    t.integer "learning_path_id", null: false
    t.integer "position", null: false
    t.string "topic", null: false
    t.string "purpose", default: "learn", null: false
    t.integer "minutes", default: 15, null: false
    t.date "scheduled_on"
    t.datetime "completed_at"
    t.json "schedule_history", default: [], null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.date "not_before"
    t.index ["learning_path_id", "completed_at", "scheduled_on", "position", "id"], name: "index_study_sessions_on_path_completed_scheduled"
    t.index ["learning_path_id", "position", "purpose"], name: "index_study_sessions_on_path_position_purpose"
    t.index ["learning_path_id", "scheduled_on", "position", "id"], name: "index_study_sessions_on_path_scheduled_position_id"
    t.index ["learning_path_id"], name: "index_study_sessions_on_learning_path_id"
  end

  create_table "summaries", force: :cascade do |t|
    t.integer "course_id", null: false
    t.string "title"
    t.string "extra_request", default: "", null: false
    t.json "content", default: {}, null: false
    t.string "status", default: "pending", null: false
    t.text "error_message"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.json "source_material_ids", default: [], null: false
    t.string "share_token"
    t.datetime "shared_at"
    t.string "language"
    t.string "generation_token"
    t.index ["course_id", "created_at"], name: "index_summaries_on_course_id_and_created_at"
    t.index ["course_id", "status"], name: "index_summaries_on_course_id_and_status"
    t.index ["course_id"], name: "index_summaries_on_course_id"
    t.index ["share_token"], name: "index_summaries_on_share_token", unique: true
  end

  create_table "users", force: :cascade do |t|
    t.string "email", null: false
    t.string "name"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "password_digest"
    t.datetime "email_confirmed_at"
    t.integer "ai_usage_count", default: 0, null: false
    t.string "ai_usage_month"
    t.boolean "weekly_recap_enabled", default: false, null: false
    t.integer "study_minutes", default: 30, null: false
    t.json "study_days", default: [1, 2, 3, 4, 5], null: false
    t.string "study_timezone", default: "UTC", null: false
    t.date "schedule_refreshed_on"
    t.string "unconfirmed_email"
    t.date "week_card_hidden_on"
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["unconfirmed_email"], name: "index_users_on_unconfirmed_email"
    t.index ["weekly_recap_enabled"], name: "index_users_on_weekly_recap_subscribers", where: "weekly_recap_enabled = TRUE AND email_confirmed_at IS NOT NULL"
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "attempts", "attempts", column: "previous_attempt_id"
  add_foreign_key "attempts", "lesson_revisions"
  add_foreign_key "attempts", "lessons"
  add_foreign_key "class_reminder_deliveries", "courses"
  add_foreign_key "class_reminder_deliveries", "push_subscriptions"
  add_foreign_key "courses", "users"
  add_foreign_key "coursework_updates", "learning_paths"
  add_foreign_key "dismissals", "courses"
  add_foreign_key "dismissals", "users"
  add_foreign_key "exam_period_reminder_deliveries", "push_subscriptions"
  add_foreign_key "exam_periods", "users"
  add_foreign_key "exams", "courses"
  add_foreign_key "exams", "exams", column: "retake_of_id"
  add_foreign_key "exercise_reveals", "lessons"
  add_foreign_key "learning_paths", "courses"
  add_foreign_key "learning_records", "attempts"
  add_foreign_key "learning_records", "courses"
  add_foreign_key "lesson_revisions", "lesson_revisions", column: "previous_revision_id", on_delete: :nullify
  add_foreign_key "lesson_revisions", "lessons"
  add_foreign_key "lessons", "lesson_revisions", column: "current_revision_id"
  add_foreign_key "lessons", "study_sessions"
  add_foreign_key "magic_links", "users"
  add_foreign_key "material_chunks", "courses"
  add_foreign_key "material_chunks", "materials"
  add_foreign_key "materials", "courses"
  add_foreign_key "nova_messages", "lesson_revisions", column: "base_revision_id"
  add_foreign_key "nova_messages", "lessons"
  add_foreign_key "pay_charges", "pay_customers", column: "customer_id"
  add_foreign_key "pay_charges", "pay_subscriptions", column: "subscription_id"
  add_foreign_key "pay_payment_methods", "pay_customers", column: "customer_id"
  add_foreign_key "pay_subscriptions", "pay_customers", column: "customer_id"
  add_foreign_key "push_subscriptions", "sessions"
  add_foreign_key "sessions", "users"
  add_foreign_key "study_sessions", "learning_paths"
  add_foreign_key "summaries", "courses"

  # Virtual tables defined in this database.
  # Note that virtual tables may not work with other database engines. Be careful if changing database.
  create_virtual_table "chunk_embeddings", "vec0", ["\n  chunk_id INTEGER PRIMARY KEY,\n  embedding FLOAT[1536] distance_metric=cosine,\n  course_id INTEGER PARTITION KEY\n"]
  create_virtual_table "lesson_searches", "fts5", ["\n  lesson_id UNINDEXED,\n  revision_id UNINDEXED,\n  title,\n  topic,\n  course,\n  headings,\n  body,\n  fuzzy,\n  tokenize = 'unicode61 remove_diacritics 2'\n"]
end
