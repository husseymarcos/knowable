class AttemptsController < ApplicationController
  rate_limit to: 10, within: 1.minute,
    by: -> { Current.user&.id || request.remote_ip },
    store: RATE_LIMIT_STORE, only: :create

  def create
    lesson = Current.user.lessons.find(params[:lesson_id])
    attributes = params.expect(attempt: %i[exercise_index response_text submission_token previous_attempt_id])
    attempt = Lesson::Practice.new(lesson).submit(attributes)
    return redirect_to lesson_path(lesson), alert: attempt.errors.full_messages.to_sentence unless attempt.persisted?

    redirect_to lesson_path(lesson, exercise_index: attempt.exercise_index, anchor: "exercise-#{attempt.exercise_index}"), notice: I18n.t("study.response_saved", locale: lesson.reading_language)
  rescue Lesson::Practice::NotReady
    head :conflict
  rescue Lesson::Practice::InvalidFollowUp
    head :unprocessable_content
  end

  def retry
    attempt = Current.user.lessons.find(params[:lesson_id]).attempts.find(params[:id])
    attempt.retry_later
    redirect_to lesson_path(attempt.lesson, exercise_index: attempt.exercise_index, anchor: "exercise-#{attempt.exercise_index}")
  end
end
