class StudyPreferencesController < ApplicationController
  include StudyPreferencesParams

  def update
    if Current.user.update(study_preferences_params)
      redirect_to settings_path, notice: "Study availability saved. Upcoming sessions updated."
    else
      redirect_to settings_path, alert: Current.user.errors.full_messages.to_sentence
    end
  end
end
