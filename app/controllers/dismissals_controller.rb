# Hides a course-setup row on Today for a week, or brings the hidden rows back.
class DismissalsController < ApplicationController
  def create
    course = Current.user.courses.find(params[:course_id])
    kind = params[:kind].to_s
    raise ActionController::BadRequest unless Dismissal::KINDS.include?(kind)

    day = study_day
    dismissal = Current.user.dismissals.find_or_initialize_by(course: course, kind: kind)
    dismissal.update!(resumes_on: day.today + 7.days)
    respond_with_card(day)
  end

  def destroy
    day = study_day
    Current.user.dismissals.active(day.today).delete_all
    respond_with_card(day)
  end

  private
    def study_day = StudyDay.new(Current.user, date: params[:date], clock: Current.study_clock)

    def respond_with_card(day)
      respond_to do |format|
        format.turbo_stream do
          render turbo_stream: turbo_stream.replace("next-actions",
            partial: "home/next_actions",
            locals: { actions: day.next_actions, dismissed_count: day.dismissed_next_actions.size, date: day.date })
        end
        format.html { redirect_to home_path(date: day.date), status: :see_other }
      end
    end
end
