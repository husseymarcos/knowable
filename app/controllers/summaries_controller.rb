class SummariesController < ApplicationController
  # Every column the index partials touch: identity/course for links and
  # dom_id, title/status/extra_request for card copy, shared_at/share_token
  # and language for the actions menu (study_text reads reading_language,
  # which falls back to course.language), timestamps for ordering and
  # cache_key_with_version. Content stays out; card_metadata is preloaded.
  INDEX_COLUMNS = %i[id course_id title status extra_request shared_at share_token language created_at updated_at].freeze

  def index
    if params[:course_id]
      @course = Current.user.courses.find(params[:course_id])
      @summaries = @course.summaries.select(INDEX_COLUMNS).includes(:course).reverse_chronologically.load
      return redirect_to course_path(@course) if @summaries.empty?

      Summary.preload_card_metadata(@summaries)
      render :course_index
    else
      @summaries = Current.user.summaries.select(INDEX_COLUMNS).includes(:course).reverse_chronologically.load
      Summary.preload_card_metadata(@summaries)
      @course = Current.user.courses.reverse_chronologically.first
    end
  end

  # Saved documents keep their reader and download URLs; new study work uses lessons.
  def new
    redirect_to Current.user.courses.find(params[:course_id])
  end

  def create
    redirect_to Current.user.courses.find(params[:course_id])
  end

  def show
    @summary = Current.user.summaries.find(params[:id])
    redirect_to @summary.course, alert: "This document could not be prepared." if @summary.error?
  end

  def destroy
    summary = Current.user.summaries.find(params[:id])
    course = summary.course
    summary.destroy!
    redirect_to course, notice: "Document deleted."
  end
end
