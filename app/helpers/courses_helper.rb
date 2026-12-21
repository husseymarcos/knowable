module CoursesHelper
  # The one-line status on a course tile, read from the course's Progress state.
  def course_tile_status(progress)
    case progress.state
    when :error then "Your study plan needs attention"
    when :completed then "Every lesson done"
    when :needs_coursework then "Add coursework to build your plan"
    else
      progress.next_session ? "Next: #{progress.next_session.topic}" : "Nova is preparing your lessons"
    end
  end
end
