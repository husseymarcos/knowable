class ExamsController < ApplicationController
  include CourseScoped

  before_action :set_course

  def create
    save_exam(@course.exams.new)
  end

  def update
    save_exam(@course.exams.find(params[:id]))
  end

  def destroy
    @course.exams.find(params[:id]).destroy!
    redirect_to course_path(@course, tab: "exams"), notice: "Exam removed. Future study sessions updated."
  end

  private
    def save_exam(exam)
      attributes = params.expect(exam: [:title, :date, :topics, positions: []]).to_h
      attributes["positions"] = Array(attributes["positions"]).compact_blank.map(&:to_i)
      if exam.update(attributes)
        return redirect_to(exam_return_path(exam), notice: exam_saved_notice) if params[:return_to] == "calendar"

        respond_to do |format|
          format.turbo_stream { render_exams }
          format.html { redirect_to exam_return_path(exam), notice: exam_saved_notice }
        end
      else
        redirect_to exam_return_path(exam), alert: exam.errors.full_messages.to_sentence
      end
    end

    # The calendar adds exams in place and returns to the month it added them to.
    def exam_return_path(exam)
      return course_path(@course, tab: "exams") unless params[:return_to] == "calendar"

      date = exam.date
      calendar_path(month: date&.strftime("%Y-%m"), date: date&.iso8601)
    end

    def exam_saved_notice
      return "Exam added. Nova moved your lessons to fit its date." if params[:return_to] == "calendar"

      "Exam saved. Upcoming lessons and reviews now fit its date and topic scope; completed work is unchanged."
    end

    def render_exams
      render turbo_stream: turbo_stream.replace(
        ActionView::RecordIdentifier.dom_id(@course, :exams),
        partial: "courses/exams",
        locals: { course: @course, overview: Course::Overview.new(@course, user: Current.user, clock: Current.study_clock) }
      )
    end
end
