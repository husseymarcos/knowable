# Saves the day-after answer on an exam and, for a retake, replaces its place
# in the exam-period plan with a new exam for the same course.
class ExamCheckInsController < ApplicationController
  before_action :set_exam

  def update
    retake = @exam.record_check_in!(
      outcome: params[:outcome],
      retake: params[:retake] == "yes",
      retake_on: params[:retake_on]
    )

    redirect_to home_path, notice: check_in_notice(params[:outcome].to_s, retake: retake.present?)
  rescue Exam::InvalidCheckIn
    redirect_to home_path, alert: t("study.exam_period.check_in_invalid")
  rescue Exam::RetakeDateRequired
    redirect_to home_path, alert: t("study.exam_period.check_in_retake_date_required")
  rescue ActiveRecord::RecordInvalid => error
    redirect_to home_path, alert: error.record.errors.full_messages.to_sentence
  end

  def destroy
    @exam.update!(check_in_dismissed_at: Time.current)
    redirect_to home_path, notice: t("study.exam_period.check_in_dismissed_notice")
  end

  private
    def set_exam
      @exam = Exam.joins(:course).where(courses: { user_id: Current.user.id }).find(params[:exam_id])
    end

    def check_in_notice(outcome, retake:)
      key =
        if retake
          :check_in_saved_retake
        elsif outcome == "good"
          :check_in_saved_good
        elsif outcome == "okay"
          :check_in_saved_okay
        else
          :check_in_saved_no_retake
        end
      t("study.exam_period.#{key}", course: @exam.course.name)
    end
end
