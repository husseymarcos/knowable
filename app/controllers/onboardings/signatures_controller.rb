class Onboardings::SignaturesController < ApplicationController
  # The poller only needs to know whether the coursework panel would render
  # differently now; the digest is built from one pluck of the user-scoped
  # course LEFT JOINed to its materials.
  def show
    signature = Course::Onboarding.signature_for_course(user: Current.user, course_id: session[:onboarding_course_id])
    return render(json: { error: "not_found" }, status: :not_found) unless signature

    render json: { signature: signature }
  end
end
