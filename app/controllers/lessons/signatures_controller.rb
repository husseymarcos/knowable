class Lessons::SignaturesController < ApplicationController
  # The poller only needs to know whether the lesson frame would render
  # differently now; the digest is built from one UNION of the lesson's
  # attempt rows and revealed digests plus its current revision.
  def show
    query = Attempt.sanitize_sql_array([ <<~SQL.squish, params[:lesson_id], params[:lesson_id], params[:lesson_id], Current.user.id ])
      SELECT id, status, updated_at, exercise_index, previous_attempt_id, outcome, NULL AS exercise_digest, 0 AS kind
      FROM "attempts" WHERE lesson_id = ?
      UNION ALL
      SELECT NULL, NULL, NULL, NULL, NULL, NULL, exercise_digest, 1
      FROM "exercise_reveals" WHERE lesson_id = ?
      UNION ALL
      SELECT NULL, NULL, NULL, NULL, NULL, NULL, CAST("lessons"."current_revision_id" AS TEXT), 2
      FROM "lessons"
      JOIN "study_sessions" ON "study_sessions"."id" = "lessons"."study_session_id"
      JOIN "learning_paths" ON "learning_paths"."id" = "study_sessions"."learning_path_id"
      JOIN "courses" ON "courses"."id" = "learning_paths"."course_id"
      WHERE "lessons"."id" = ? AND "courses"."user_id" = ?
    SQL
    updated_at_type = Attempt.type_for_attribute(:updated_at)
    rows = []
    reveal_digests = []
    found = false
    current_revision_id = nil
    Attempt.connection.select_rows(query).each do |id, status, updated_at, exercise_index, previous_attempt_id, outcome, exercise_digest, kind|
      if kind.to_i == 1
        reveal_digests << exercise_digest
      elsif kind.to_i == 2
        found = true
        current_revision_id = exercise_digest
      else
        rows << [ id, status, updated_at && updated_at_type.cast(updated_at), exercise_index, previous_attempt_id, outcome ]
      end
    end
    return render(json: { error: "not_found" }, status: :not_found) unless found

    render json: { signature: Lesson::Practice.signature_for(rows, current_revision_id: current_revision_id, reveal_digests: reveal_digests) }
  end
end
