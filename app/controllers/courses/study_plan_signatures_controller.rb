class Courses::StudyPlanSignaturesController < ApplicationController
  # The poller only needs to know whether the study-plan frame would render
  # differently now; the digest is built from one plucked learning-path row
  # plus counts of the sessions and materials behind it.
  def show
    course = Current.user.courses.find_by(id: params[:course_id])
    return render(json: { error: "not_found" }, status: :not_found) unless course

    path_id, status, updated_at, error_message = LearningPath.where(course_id: course.id).pluck(:id, :status, :updated_at, :error_message).first || [ nil, nil, nil, nil ]
    render json: { signature: Course::Overview.study_plan_signature_for(status: status, updated_at: updated_at, error_message: error_message, sessions_count: path_id ? StudySession.where(learning_path_id: path_id).count : 0, materials_count: course.materials.count) }
  end
end
