class PrepareLessonsJob < ApplicationJob
  discard_on ActiveJob::DeserializationError

  # Lessons the student is about to open: today's and tomorrow's, so waiting is rare.
  # Anything later is prepared on demand when the session starts.
  PREFETCH_DAYS = 1

  def perform(path, requested_session = nil)
    return unless path.ready?

    sessions = path.study_sessions.unfinished.where.missing(:lesson)
    sessions = if requested_session
      sessions.where(id: requested_session.id)
    else
      sessions.where(scheduled_on: ..prefetch_through(path))
    end
    sessions.order(:scheduled_on, :position, :id).each(&:prepare_lesson!)
  end

  private
    def prefetch_through(path)
      StudyClock.new(path.course.user).today + PREFETCH_DAYS
    end
end
