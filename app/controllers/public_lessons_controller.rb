class PublicLessonsController < ApplicationController
  skip_before_action :authenticate
  def show
    @lesson = Lesson.ready.where.not(shared_at: nil).find_by!(share_token: params[:token])
  end
end
