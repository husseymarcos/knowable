# The optional study map follows the path's milestones without owning its lessons.
# Requests and jobs cross this seam; freshness, retry and publication stay here.
class LearningPath::Presentation
  FAILURE_MESSAGE = "We couldn’t draw your study map. Please retry.".freeze

  def initialize(path)
    @path = path
  end

  def generate!(milestones = @path.milestones)
    return unless missing_for?(milestones)

    result = Ai::Teaching.presentation(milestones: milestones, topic: @path.course.name, language: @path.course.language)
    document = LearningPath::HtmlDocument.new(result.fetch("html"), positions: (0...milestones.size).to_a)
    @path.with_lock do
      @path.update!(presentation_html: document.html, error_message: nil) if missing_for?(milestones)
    end
  end

  def failed!(milestones)
    @path.with_lock do
      @path.update!(error_message: FAILURE_MESSAGE) if missing_for?(milestones)
    end
  end

  def retry_later
    @path.with_lock do
      return false unless missing_for?(@path.milestones) && @path.error_message.present?

      @path.update!(error_message: nil)
      enqueue
      true
    end
  end

  # Invalidation happens in the milestone write. Generation is no longer
  # enqueued automatically (nothing renders the map); retry_later enqueues.
  def invalidate
    @path.presentation_html = nil
    @path.error_message = nil
  end

  private
    def missing_for?(milestones)
      @path.ready? && milestones.any? && @path.milestones == milestones && @path.presentation_html.blank?
    end

    def enqueue
      GenerateStudyPathPresentationJob.perform_later(@path, @path.milestones)
    end
end
