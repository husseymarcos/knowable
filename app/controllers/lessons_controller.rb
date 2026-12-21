class LessonsController < ApplicationController
  before_action :set_lesson

  def show
    @messages = @lesson.nova_messages.order(:id)
    @previous_session, @next_session = @lesson.study_session.learning_path.sessions_around(@lesson.study_session)
    ActiveRecord::Associations::Preloader.new(records: [ @previous_session, @next_session ].compact, associations: :lesson_card).call
    @practice = Lesson::Practice.new(@lesson)
    total, done = Current.user.study_sessions.where(scheduled_on: Current.study_clock.today).pick(Arel.sql("COUNT(*)"), Arel.sql("COUNT(completed_at)"))
    @today_progress = { done: done.to_i, total: total.to_i } if total.to_i.positive?
    @reward = StudyDay.new(Current.user, clock: Current.study_clock).reward if params[:celebrate] == "1"
  end

  def retry
    @lesson.retry_later
    redirect_to @lesson
  end

  def undo
    @lesson.undo! if @lesson.ready?
    redirect_to @lesson, notice: I18n.t("study.previous_lesson_restored", locale: @lesson.reading_language)
  end

  def reveal
    index = Lesson::Practice.new(@lesson).reveal!(params[:exercise_index])
    redirect_to lesson_path(@lesson, exercise_index: index, anchor: "exercise-#{index}")
  rescue Lesson::Practice::NotReady
    head :conflict
  rescue Lesson::Practice::InvalidExercise
    head :unprocessable_content
  end

  def download
    return head :conflict unless @lesson.ready?
    html = render_to_string(template: "lessons/export", layout: false)
    send_data html, filename: "#{@lesson.title.parameterize}.html", type: "text/html", disposition: "attachment"
  end

  def reference
    return head :conflict unless @lesson.ready?
    if params[:download] == "1"
      html = render_to_string(template: "lessons/reference_export", layout: false)
      send_data html, filename: "#{@lesson.title.parameterize}-reference.html", type: "text/html", disposition: "attachment"
    end
  end

  private
    def set_lesson
      @lesson = Current.user.lessons.find(params[:id])
    end
end
