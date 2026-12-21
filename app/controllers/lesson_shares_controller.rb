class LessonSharesController < ApplicationController
  def create
    lesson = Current.user.lessons.find(params[:lesson_id])
    return head :conflict unless lesson.ready?
    lesson.share!
    redirect_to lesson, notice: I18n.t("study.sharing_enabled", locale: lesson.reading_language)
  end

  def destroy
    lesson = Current.user.lessons.find(params[:lesson_id])
    lesson.unshare!
    redirect_to lesson, notice: I18n.t("study.sharing_disabled", locale: lesson.reading_language)
  end
end
