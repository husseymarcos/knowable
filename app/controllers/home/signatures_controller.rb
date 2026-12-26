class Home::SignaturesController < ApplicationController
  # The poller only needs to know whether Today would render differently now;
  # the digest is built from one pluck of the student's learning paths.
  def show
    render json: { signature: LearningPath.preparing_signature_for(Current.user) }
  end
end
