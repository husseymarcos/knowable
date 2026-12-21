class SummariesController < ApplicationController
  def index
    if params[:course_id]
      @course = Current.user.courses.find(params[:course_id])
      @summaries = @course.summaries.reverse_chronologically.load
      return redirect_to course_path(@course) if @summaries.empty?

      render :course_index
    else
      @summaries = Current.user.summaries.includes(:course).reverse_chronologically.load
      @course = Current.user.courses.reverse_chronologically.first
    end
  end

  # Saved documents keep their reader and download URLs; new study work uses lessons.
  def new
    redirect_to Current.user.courses.find(params[:course_id])
  end

  def create
    redirect_to Current.user.courses.find(params[:course_id])
  end

  def show
    @summary = Current.user.summaries.find(params[:id])
    redirect_to @summary.course, alert: "This document could not be prepared." if @summary.error?
  end

  def destroy
    summary = Current.user.summaries.find(params[:id])
    course = summary.course
    summary.destroy!
    redirect_to course, notice: "Document deleted."
  end
end
