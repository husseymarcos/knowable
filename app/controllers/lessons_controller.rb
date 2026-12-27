class LessonsController < ApplicationController
  before_action :set_lesson

  def show
    # A refresh of the lesson frame replaces only that frame; the path around it
    # is discarded, so building it (which loads every study session) is wasted work.
    lesson_frame_refresh = turbo_frame_request? && request.headers["Turbo-Frame"] == ActionView::RecordIdentifier.dom_id(@lesson)
    @messages = lesson_frame_refresh && !@lesson.ready? ? [] : @lesson.nova_messages.order(:id)
    session = @lesson.study_session
    if lesson_frame_refresh
      # sessions_around only reads study_sessions and the view's course delegate
      # only needs course_id, so install a narrow path (no source_notes payload).
      learning_path = narrow_learning_path(session)
      @previous_session, @next_session = learning_path.sessions_around(session)
      ActiveRecord::Associations::Preloader.new(records: [ @previous_session, @next_session ].compact, associations: :lesson_card).call
    else
      @path = StudyPath.new(Current.user, clock: Current.study_clock)
      path_sessions = @path.sessions_for_path(session.learning_path_id)
      # Share the study path's loaded sessions (lesson cards preloaded) for the
      # neighbours, computed after its schedule refresh so they match the path
      # rendered below; the narrow path stays, since the study path's preloaded
      # course lacks columns (e.g. language) this view reads.
      learning_path = narrow_learning_path(session)
      @previous_session, @next_session = learning_path.sessions_around(session, path_sessions)
    end
    @practice = Lesson::Practice.new(@lesson)
    @reward = StudyDay.new(Current.user, clock: Current.study_clock).reward if params[:celebrate] == "1"
    # Only the lazy sources frame (or its no-JS link) asks for the snapshot;
    # a normal open never pays to render or parse it.
    @show_sources = params[:sources] == "1"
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
    # Installs (or returns) a path carrying only id and course_id, so neither
    # sessions_around nor the view's course delegate loads its payload.
    def narrow_learning_path(session)
      unless session.association(:learning_path).loaded?
        session.association(:learning_path).target =
          LearningPath.select(:id, :course_id).find(session.learning_path_id)
      end
      session.learning_path
    end

    def set_lesson
      @lesson = Current.user.lessons.find(params[:id])
    end
end
