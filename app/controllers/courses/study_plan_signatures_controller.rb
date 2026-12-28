class Courses::StudyPlanSignaturesController < ApplicationController
  # The poller only needs to know whether the study-plan frame would render
  # differently now. One row carries everything the digest is built from:
  # the user-scoped course LEFT JOINed to its learning path, plus session
  # and material counts as subqueries. A course with no path still yields
  # a row (nil path fields, zero sessions), so the absent-course 404 is
  # the only missing-row case.
  def show
    signature = Course::Overview.study_plan_signature_for_course(user: Current.user, course_id: params[:course_id])
    return render(json: { error: "not_found" }, status: :not_found) unless signature

    render json: { signature: signature }
  end
end
