module Localizable
  extend ActiveSupport::Concern

  included do
    validates :language, inclusion: { in: Course::LANGUAGES.values }, allow_nil: true
  end

  def reading_language = language.presence || course.language
end
