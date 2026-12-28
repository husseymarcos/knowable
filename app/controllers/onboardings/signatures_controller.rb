class Onboardings::SignaturesController < ApplicationController
  def show
    signature = Course::Onboarding.signature_for_course(user: Current.user, course_id: session[:onboarding_course_id])
    return render(json: { error: "not_found" }, status: :not_found) unless signature

    render json: { signature: signature }
  end
end
