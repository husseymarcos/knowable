class PagesController < ApplicationController
  skip_before_action :authenticate
  before_action :redirect_authenticated_to_home, only: :home

  def home
    @sample_lessons = SampleLesson.all
    @featured_lesson = SampleLesson.featured
  end

  def sample_lesson
    @sample_lesson = SampleLesson.find(params[:topic])
    @document = SampleLesson.document_for(@sample_lesson)
    @sample_lessons = SampleLesson.all
  end

  def sample_summary
    @summary = SampleSummary.load
  end

  def sample_pdf
    expires_in 1.day, public: true
    send_file Rails.root.join("config/samples/big-o.pdf"), filename: "knowable-big-o-summary.pdf", type: "application/pdf", disposition: "attachment"
  end

  def privacy
  end

  def pricing
  end

  def lecture_slides_to_study_plan
    @featured_lesson = SampleLesson.featured
  end

  def exam_study_plan_maker
    @featured_lesson = SampleLesson.featured
  end

  def compare_gemini_notebook
  end

  def compare_studyfetch
  end

  private
    def redirect_authenticated_to_home
      redirect_to signed_in_root_path if authenticated?
    end
end
