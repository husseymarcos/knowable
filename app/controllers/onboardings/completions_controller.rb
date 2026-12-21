class Onboardings::CompletionsController < ApplicationController
  include StudyPreferencesParams

  def create
    course = Current.user.courses.find_by(id: session[:onboarding_course_id])
    return redirect_to(home_path) unless course

    completion = Course::Onboarding.new(course).complete!(study_preferences: study_preferences)
    session.delete(:onboarding_course_id)
    track_event("course_created", material_count: completion.material_count, is_pro: Current.user.pro?)
    failed = completion.failed_count
    failed_notice = "#{ActionController::Base.helpers.pluralize(failed, 'file')} could not be prepared. Retry #{failed == 1 ? 'it' : 'them'} from your course."
    redirect_to completion.destination, notice: (failed_notice if failed.positive?)
  rescue Course::Onboarding::MaterialsPreparing
    redirect_to onboarding_path, alert: "Your materials are still being prepared."
  rescue ActiveRecord::RecordInvalid => error
    raise unless error.record == Current.user

    redirect_to onboarding_path(step: 3), alert: error.record.errors.full_messages.to_sentence
  end

  private
    def study_preferences
      study_preferences_params if params[:user]
    end
end
