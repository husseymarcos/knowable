class StudySessionsController < ApplicationController
  def create
    session = Current.user.study_sessions.find(params[:id])
    lesson = session.prepare_lesson!
    redirect_to lesson_path(lesson)
  end
  def update
    study_session = Current.user.study_sessions.find(params[:id])
    attributes = params.expect(study_session: %i[completed not_before])
    if attributes[:completed] == "1"
      study_session.update!(completed_at: Time.current) unless study_session.completed?
    elsif !study_session.completed?
      requested = Date.iso8601(attributes[:not_before].to_s)
      return redirect_to home_path, alert: "Choose today or a future day." if requested < Current.study_clock.today
      study_session.update!(not_before: requested)
    end
    if attributes[:completed] == "1" && params[:return_to] == "lesson" && study_session.lesson
      celebrate = StudyDay.new(Current.user, clock: Current.study_clock).reward ? { celebrate: "1" } : {}
      return redirect_to lesson_path(study_session.lesson, anchor: "practice", **celebrate), notice: I18n.t("study.session_completed", locale: study_session.lesson.reading_language)
    end
    redirect_to home_path, notice: "Study calendar updated. Completion records participation, not demonstrated understanding."
  rescue Date::Error
    redirect_to home_path, alert: "Choose a valid date."
  end
end
