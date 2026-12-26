class Lessons::SignaturesController < ApplicationController
  # The poller only needs to know whether the lesson frame would render
  # differently now; the digest is built from one pluck of the lesson's
  # attempts rows plus its current revision and revealed digests.
  def show
    lesson = Current.user.lessons.find_by(id: params[:lesson_id])
    return render(json: { error: "not_found" }, status: :not_found) unless lesson

    rows = lesson.attempts.order(:id).pluck(:id, :status, :updated_at, :exercise_index, :previous_attempt_id, :outcome)
    render json: { signature: Lesson::Practice.signature_for(rows, current_revision_id: lesson.current_revision_id, reveal_digests: lesson.exercise_reveals.pluck(:exercise_digest)) }
  end
end
