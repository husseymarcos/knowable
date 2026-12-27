class MaterialsController < ApplicationController
  include CourseScoped

  before_action :set_course, only: %i[ create destroy_all ]
  before_action :set_material, only: %i[ show destroy ]

  def create
    files = Array(params[:files]).compact_blank
    # Keyed on return_to only, never onboarding_stream?: a non-turbo onboarding upload still
    # redirects to the onboarding shelf that renders the thumbnail.
    result = Material::Intake.new(@course).submit(files, preview: params[:return_to] == "onboarding")

    return refuse_upload("Choose at least one file.") if result.empty?
    return refuse_upload(result.message) unless result.accepted?

    track_event("material_uploaded", file_count: files.size, is_pro: Current.user.pro?)

    if onboarding_stream?
      render_onboarding_upload(result)
    else
      redirect_to return_path(@course), notice: "Material added.", status: :see_other
    end
  end

  def show
    page = params[:page].to_s if @material.pdf? && params[:page].to_s.match?(/\A[1-9]\d*\z/)
    redirect_to rails_blob_path(@material.file, disposition: "inline", anchor: ("page=#{page}" if page))
  end

  def destroy
    course = @material.course
    @material.destroy!
    respond_after_deletion(course, notice: "File deleted.")
  end

  def destroy_all
    Material.transaction { @course.materials.each(&:destroy!) }
    respond_after_deletion(@course, notice: "All coursework removed.")
  end

  private
    def onboarding_stream?
      params[:return_to] == "onboarding" && request.format.turbo_stream?
    end

    def render_onboarding_upload(result)
      onboarding = Course::Onboarding.new(@course, materials: Material.preload_preview_images(@course.materials.with_attached_file.reverse_chronologically.load))
      render turbo_stream: onboarding_streams(onboarding, reveal_ids: result.materials.map(&:id))
    end

    def refuse_upload(message)
      if onboarding_stream?
        plan = @course.user.plan
        remaining = plan.limit_for(:materials) - @course.materials.count
        render turbo_stream: turbo_stream.replace(
          helpers.dom_id(@course, :onboarding_upload),
          partial: "onboardings/upload",
          locals: { course: @course, compact: @course.materials.exists?, error: message, plan: plan, remaining: remaining }
        )
      else
        redirect_to return_path(@course), alert: message, status: :see_other
      end
    end

    def respond_after_deletion(course, notice:)
      if onboarding_stream?
        onboarding = Course::Onboarding.new(course, materials: Material.preload_preview_images(course.materials.with_attached_file.reverse_chronologically.load))
        render turbo_stream: onboarding_streams(onboarding)
      else
        redirect_to return_path(course), notice: notice, status: :see_other
      end
    end

    # The shelf, uploader and its helper copy all move together after an in-place change.
    def onboarding_streams(onboarding, reveal_ids: [])
      plan = onboarding.course.user.plan
      remaining = plan.limit_for(:materials) - onboarding.materials.size
      [
        turbo_stream.replace("onboarding_materials", partial: "onboardings/coursework", locals: { onboarding: onboarding, reveal_ids: reveal_ids }),
        turbo_stream.update("onboarding_upload_extras", partial: "onboardings/upload_extras", locals: { onboarding: onboarding }),
        turbo_stream.replace(helpers.dom_id(onboarding.course, :onboarding_upload), partial: "onboardings/upload",
          locals: { course: onboarding.course, compact: onboarding.materials.any?, plan: plan, remaining: remaining }),
        turbo_stream.replace("onboarding_material_count", partial: "onboardings/material_count", locals: { onboarding: onboarding })
      ]
    end

    def set_material
      @material = Current.user.materials.find(params[:id])
    end

    def return_path(course)
      case params[:return_to]
      when "onboarding" then onboarding_path
      when "path" then course_path(course)
      else course_path(course, tab: "materials")
      end
    end
end
