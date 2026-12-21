class LearningPathsController < ApplicationController
  include CourseScoped

  rate_limit to: 5, within: 1.minute,
    by: -> { Current.user&.id || request.remote_ip },
    store: RATE_LIMIT_STORE, only: %i[ create propose ]

  before_action :set_course

  def create
    return redirect_to course_path(@course) if @course.learning_path
    if params[:from_topic] == "1"
      topic = params[:topic].to_s.strip.first(500)
      return redirect_to @course, alert: "Enter a course topic to research." if topic.blank?
      @course.create_learning_path!(topic: topic, material_ids: [])
      return redirect_to course_path(@course), notice: "Nova is finding trusted sources for your topic."
    end
    result = @course.sync_learning_path!(material_ids: params[:material_ids])
    return redirect_to @course, alert: "Choose processed coursework for your path." if result.invalid?

    redirect_to course_path(@course), notice: "Nova is preparing your study path."
  end

  def show
    redirect_to home_path
  end

  def priority
    path = @course.learning_path
    position = Integer(params[:position], exception: false)
    if path&.ready? && position && position.between?(0, path.milestones.size - 1)
      path.update!(priority_position: position)
    end
    redirect_to course_path(@course)
  end

  def retry
    @course.learning_path&.retry_later
    redirect_to course_path(@course)
  end

  def propose
    path = @course.learning_path
    return redirect_to @course unless path&.ready?

    automatic = params[:automatic] == "1"
    result = @course.sync_learning_path!(material_ids: params[:material_ids], automatic: automatic)
    return redirect_to course_path(@course), alert: "Choose processed coursework." if result.invalid?

    redirect_to course_path(@course), notice: automatic ? "Nova is updating your study path." : "Nova is preparing a coursework update for your review."
  end

  def apply
    update = @course.learning_path&.coursework_updates&.where(applied_at: nil, status: :ready)&.order(id: :desc)&.first
    update&.apply!
    redirect_to course_path(@course), notice: "Coursework update applied. Previous lessons and responses are preserved."
  rescue Generatable::UserError => error
    redirect_to course_path(@course), alert: error.message
  rescue RuntimeError => error
    Rails.error.report(error)
    redirect_to course_path(@course), alert: Generatable::GENERIC_ERROR_MESSAGE
  end
end
