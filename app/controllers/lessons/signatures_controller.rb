class Lessons::SignaturesController < ApplicationController
  # The poller only needs to know whether the lesson frame would render
  # differently now; the digest is built from one UNION of the lesson's
  # attempt rows and revealed digests plus its current revision.
  def show
    lesson = Current.user.lessons.find_by(id: params[:lesson_id])
    return render(json: { error: "not_found" }, status: :not_found) unless lesson

    query = Attempt.sanitize_sql_array([ <<~SQL.squish, lesson.id, lesson.id ])
      SELECT id, status, updated_at, exercise_index, previous_attempt_id, outcome, NULL AS exercise_digest, 0 AS kind
      FROM "attempts" WHERE lesson_id = ?
      UNION ALL
      SELECT NULL, NULL, NULL, NULL, NULL, NULL, exercise_digest, 1
      FROM "exercise_reveals" WHERE lesson_id = ?
    SQL
    updated_at_type = Attempt.type_for_attribute(:updated_at)
    rows = []
    reveal_digests = []
    Attempt.connection.select_rows(query).each do |id, status, updated_at, exercise_index, previous_attempt_id, outcome, exercise_digest, kind|
      if kind.to_i == 1
        reveal_digests << exercise_digest
      else
        rows << [ id, status, updated_at && updated_at_type.cast(updated_at), exercise_index, previous_attempt_id, outcome ]
      end
    end
    render json: { signature: Lesson::Practice.signature_for(rows, current_revision_id: lesson.current_revision_id, reveal_digests: reveal_digests) }
  end
end
