module StudyPreferencesParams
  extend ActiveSupport::Concern

  private
    def study_preferences_params
      attributes = params.expect(user: [ :study_minutes, :study_timezone, study_days: [] ]).to_h
      attributes["study_days"] = Array(attributes["study_days"]).compact_blank.map(&:to_i)
      attributes
    end
end
