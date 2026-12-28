class Courses::MaterialsSignaturesController < ApplicationController
  # The poller only needs to know whether the materials frame would render
  # differently now; the digest is built from one pluck of the user-scoped
  # course LEFT JOINed to its materials and their blobs (with filenames, for
  # the lessons citing each file; the course id row doubles as the 404 check)
  # and one pluck of the path's milestones with the sessions' positions folded
  # in as a group_concat subquery.
  def show
    signature = Course::Overview.materials_signature_for_course(user: Current.user, course_id: params[:course_id], today: Current.study_clock.today)
    return render(json: { error: "not_found" }, status: :not_found) unless signature

    render json: { signature: signature }
  end
end
