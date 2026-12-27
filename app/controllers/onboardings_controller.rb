class OnboardingsController < ApplicationController
  before_action :set_course
  before_action :redirect_returning_user

  def show
    @course ||= Current.user.courses.new
    @onboarding = build_onboarding
  end

  def create
    return redirect_to(home_path) if Current.user.courses.exists?
    @course, = Current.user.create_course!(course_params)
    session[:onboarding_course_id] = @course.id
    redirect_to onboarding_path
  rescue User::CourseLimitExceeded
    redirect_to pricing_path, alert: Current.user.plan.refusal_for(:courses)
  rescue ActiveRecord::RecordInvalid => error
    @course = error.record
    @onboarding = build_onboarding
    render :show, status: :unprocessable_content
  end

  def update
    return redirect_to(home_path) unless @course

    if @course.update(course_params)
      redirect_to onboarding_path
    else
      # The course form belongs to step 1, so a rejected edit stays there.
      @onboarding = build_onboarding(requested_step: "1")
      render :show, status: :unprocessable_content
    end
  end

  private
    def set_course
      @course = Current.user.courses.find_by(id: session[:onboarding_course_id])
      session.delete(:onboarding_course_id) if session[:onboarding_course_id] && !@course
    end

    def redirect_returning_user
      redirect_to home_path if !@course && Current.user.courses.exists?
    end

    def course_params
      params.expect(course: [:name, :description, :emoji, :class_time, :remote, :meeting_url, class_days: []])
    end

    def build_onboarding(requested_step: params[:step])
      materials = @course&.persisted? ? Material.preload_preview_images(@course.materials.with_attached_file.reverse_chronologically.load) : []
      Course::Onboarding.new(@course, materials: materials, requested_step: requested_step)
    end
end
