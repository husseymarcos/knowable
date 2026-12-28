class Lessons::SignaturesController < ApplicationController
  # The poller only needs to know whether the lesson frame would render
  # differently now; the digest is built from one UNION of the lesson's
  # attempt rows and revealed digests plus its current revision.
  def show
    signature = Lesson::Practice.signature_for_lesson(lesson_id: params[:lesson_id], user_id: Current.user.id)
    return render(json: { error: "not_found" }, status: :not_found) unless signature

    render json: { signature: signature }
  end
end
