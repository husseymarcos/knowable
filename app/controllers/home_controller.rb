class HomeController < ApplicationController
  def show
    @study_day = StudyDay.new(Current.user, date: params[:date], clock: Current.study_clock)
  end
end
