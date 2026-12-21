# Prepared lessons stay independent of user accounts and live generation.
class SampleLesson
  # The lesson the hero and the examples section both offer, so its slug and duration are
  # stated once rather than restated in two partials.
  FEATURED_SLUG = "big-o".freeze

  def self.all
    @all ||= YAML.safe_load_file(Rails.root.join("config/samples/lessons.yml"))
  end

  def self.find(slug)
    by_slug.fetch(slug) { raise ActiveRecord::RecordNotFound }
  end

  def self.featured
    find(FEATURED_SLUG)
  end

  def self.document_for(lesson)
    @documents ||= {}
    @documents[lesson.fetch("slug")] ||= Lesson::HtmlDocument.new(lesson.fetch("html"))
  end

  def self.by_slug
    @by_slug ||= all.index_by { |lesson| lesson.fetch("slug") }
  end
  private_class_method :by_slug
end
