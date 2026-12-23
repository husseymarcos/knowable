class HomeController < ApplicationController
  def show
    @study_day = StudyDay.new(Current.user, clock: Current.study_clock)
  end
end
