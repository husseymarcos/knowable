class PrepareLessonsJob < ApplicationJob
  discard_on ActiveJob::DeserializationError

  # Lessons the student is about to open: today's and tomorrow's, so waiting is rare.
  # Anything later is prepared on demand when the session starts.
  PREFETCH_DAYS = 1

  def perform(path, requested_session = nil)
    return unless path.ready?

    sessions = if requested_session
      path.study_sessions.unfinished.where.missing(:lesson).where(id: requested_session.id)
    else
      path.lessons_to_prepare_through(prefetch_through(path))
    end
    sessions.order(:scheduled_on, :position, :id).each(&:prepare_lesson!)
  end

  private
    def prefetch_through(path)
      StudyClock.new(path.course.user).today + PREFETCH_DAYS
    end
end
