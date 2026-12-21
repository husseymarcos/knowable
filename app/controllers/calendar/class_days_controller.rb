class Calendar::ClassDaysController < ApplicationController
  # A class is the course's weekly meeting: add the picked weekday to its class days.
  def create
    course = Current.user.courses.find(params[:course_id])
    date = Date.iso8601(params[:date].to_s)
    class_time = params[:class_time].to_s

    if class_time.blank?
      redirect_to calendar_path(month: date.strftime("%Y-%m"), date: date.iso8601), alert: "Choose a class start time."
    elsif course.update(class_days: course.class_days | [date.wday], class_time: class_time)
      redirect_to calendar_path(month: date.strftime("%Y-%m"), date: date.iso8601), notice: "Class added. #{Date::DAYNAMES[date.wday]} at #{class_time} now repeats on your calendar."
    else
      redirect_to calendar_path(month: date.strftime("%Y-%m"), date: date.iso8601), alert: course.errors.full_messages.to_sentence
    end
  rescue ArgumentError
    redirect_to calendar_path, alert: "Choose a class date and time."
  end
end
