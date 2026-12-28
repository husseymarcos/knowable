class Courses::StudyPlanSignaturesController < ApplicationController
  def show
    signature = Course::Overview.study_plan_signature_for_course(user: Current.user, course_id: params[:course_id])
    return render(json: { error: "not_found" }, status: :not_found) unless signature

    render json: { signature: signature }
  end
end
