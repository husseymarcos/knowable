class Onboardings::SignaturesController < ApplicationController
  # The poller only needs to know whether the coursework panel would render
  # differently now; the digest is built from one pluck of the materials rows.
  def show
    course = Current.user.courses.find_by(id: session[:onboarding_course_id])
    return render(json: { error: "not_found" }, status: :not_found) unless course

    rows = course.materials.order(:id).pluck(:id, :status, :updated_at)
    render json: { signature: Course::Onboarding.signature_for(rows) }
  end
end
