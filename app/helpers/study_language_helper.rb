module StudyLanguageHelper
  def study_text(key, record: nil, **options)
    record ||= @lesson || @summary || @course
    locale = record.respond_to?(:reading_language) ? record.reading_language : (record&.language || "en")
    locale = "en" unless Course::LANGUAGES.value?(locale)
    t("study.#{key}", locale: locale, **options)
  end

  # Nova's chrome is English for every lesson. Only its answers follow the lesson language.
  def nova_text(key, **options)
    t("study.#{key}", locale: :en, **options)
  end
end
