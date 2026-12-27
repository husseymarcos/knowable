class CoursesController < ApplicationController
  TABS = %w[path materials exams details].freeze

  before_action :set_course, only: %i[ show update destroy ]

  def index
    @courses = Current.user.courses.reverse_chronologically.includes(:learning_path).load
    @progress = Progress.for_courses(@courses, today: Current.study_clock.today)
  end

  def show
    return render_materials_frame if materials_frame?
    return render_study_plan_frame if study_plan_frame?

    @overview = Course::Overview.new(@course, user: Current.user, clock: Current.study_clock)
    @tab = TABS.include?(params[:tab]) ? params[:tab] : TABS.first
  end

  def new
    @course = Current.user.courses.new
  end

  def create
    files = Array(params[:files]).compact_blank

    @course, @result = Current.user.create_course!(course_params, files: files)

    return redirect_to(new_course_path, alert: @result.message) unless @course

    track_event("course_created", material_count: files.size, is_pro: Current.user.pro?)

    redirect_to @course
  rescue User::CourseLimitExceeded
    redirect_to new_course_path, alert: Current.user.plan.refusal_for(:courses)
  rescue ActiveRecord::RecordInvalid => error
    @course = error.record
    render :new, status: :unprocessable_content
  end

  def update
    if @course.update(course_params)
      return render_settings_saved if settings_row_stream?
      return render_course_identity if params[:inline_update] && request.format.turbo_stream?

      redirect_after_update
    else
      return render_update_failure unless settings_row_stream?

      render_settings_errors
    end
  end

  def destroy
    @course.destroy!
    redirect_to home_path, notice: "Course deleted."
  end

  private
    def materials_frame?
      turbo_frame_request? && request.headers["Turbo-Frame"] == ActionView::RecordIdentifier.dom_id(@course, :materials)
    end

    def render_materials_frame
      render partial: "courses/materials_list", locals: { course: @course, overview: Course::Overview.new(@course, user: Current.user, clock: Current.study_clock) }
    end

    def study_plan_frame?
      turbo_frame_request? && request.headers["Turbo-Frame"] == ActionView::RecordIdentifier.dom_id(@course, :study_plan)
    end

    def render_study_plan_frame
      render partial: "courses/path", locals: { course: @course, overview: Course::Overview.new(@course, user: Current.user, clock: Current.study_clock) }
    end

    def settings_row_stream?
      params[:row].present? && request.format.turbo_stream?
    end

    def redirect_after_update
      return redirect_to course_path(@course, tab: "details"), notice: "Course updated." unless params[:return_to] == "course"

      redirect_to @course
    end

    # Icon and color pickers replace only the parts of the page that show them,
    # so the visit keeps its tab, scroll position and open panels.
    def render_course_identity
      @overview = Course::Overview.new(@course, user: Current.user, clock: Current.study_clock)

      render turbo_stream: [
        turbo_stream.replace("course-context", partial: "courses/identity", locals: { course: @course, overview: @overview }),
        turbo_stream.replace("navigation-courses", partial: "shared/course_nav", locals: { courses: helpers.design_navigation_courses, current_course: @course })
      ]
    end

    def render_update_failure
      @overview = Course::Overview.new(Current.user.courses.find(@course.id), user: Current.user, clock: Current.study_clock)
      @tab = params[:row].present? ? "details" : TABS.first
      @settings_open_row = params[:row]
      render :show, status: :unprocessable_content
    end

    def render_settings_saved
      overview = Course::Overview.new(@course, user: Current.user, clock: Current.study_clock)
      render turbo_stream: [
        turbo_stream.replace("course-settings", partial: "courses/settings", locals: { course: @course }),
        turbo_stream.replace("course-context", partial: "courses/identity", locals: { course: @course, overview: overview }),
        turbo_stream.replace("navigation-courses", partial: "shared/course_nav", locals: { courses: helpers.design_navigation_courses, current_course: @course }),
        turbo_stream.append("flash", partial: "shared/flash_messages", locals: { notice: "Saved." })
      ]
    end

    def render_settings_errors
      render turbo_stream: turbo_stream.replace("course-settings", partial: "courses/settings", locals: { course: @course, open_row: params[:row] }), status: :unprocessable_content
    end

    def set_course
      @course = Current.user.courses.find(params[:id])
    end

    def course_params
      params.expect(course: [:name, :description, :emoji, :color, :language, :teaching_notes, :class_time, :remote, :meeting_url, class_days: []])
    end
end
