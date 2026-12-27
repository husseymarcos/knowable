class Courses::StudyPlanSignaturesController < ApplicationController
  # The poller only needs to know whether the study-plan frame would render
  # differently now. One row carries everything the digest is built from:
  # the user-scoped course LEFT JOINed to its learning path, plus session
  # and material counts as subqueries. A course with no path still yields
  # a row (nil path fields, zero sessions), so the absent-course 404 is
  # the only missing-row case. Raw updated_at comes back as a String, so
  # it is cast through the attribute type to match the loaded record's
  # iso8601(6) rendering byte for byte.
  def show
    query = LearningPath.sanitize_sql_array([ <<~SQL.squish, params[:course_id], Current.user.id ])
      SELECT learning_paths.status, learning_paths.updated_at, learning_paths.error_message,
        (SELECT COUNT(*) FROM study_sessions WHERE study_sessions.learning_path_id = learning_paths.id) AS sessions_count,
        (SELECT COUNT(*) FROM materials WHERE materials.course_id = courses.id) AS materials_count
      FROM courses
      LEFT JOIN learning_paths ON learning_paths.course_id = courses.id
      WHERE courses.id = ? AND courses.user_id = ?
      LIMIT 1
    SQL
    row = LearningPath.connection.select_rows(query).first
    return render(json: { error: "not_found" }, status: :not_found) unless row

    status, raw_updated_at, error_message, sessions_count, materials_count = row
    updated_at = raw_updated_at.present? ? LearningPath.type_for_attribute(:updated_at).cast(raw_updated_at) : nil
    render json: { signature: Course::Overview.study_plan_signature_for(status: status, updated_at: updated_at, error_message: error_message, sessions_count: sessions_count, materials_count: materials_count) }
  end
end
