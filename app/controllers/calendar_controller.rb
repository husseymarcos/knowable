class CalendarController < ApplicationController
  def show
    @calendar = Calendar::Month.new(Current.user, params, clock: Current.study_clock)
  end
end
