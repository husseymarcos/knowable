module LessonHelper
  def create_ready_lesson(course = courses(:physics), topic: "Sample lesson", shared: false, html: nil, exercises: [], reference_html: nil)
    path = course.learning_path || course.create_learning_path!
    path.update!(status: :ready, source_notes: path.source_notes.presence || "notes.txt")
    next_position = (path.study_sessions.maximum(:position) || -1) + 1
    session = path.study_sessions.create!(topic: topic, position: next_position, minutes: 15)
    lesson = session.create_lesson!(status: :ready, title: topic)
    revision = lesson.lesson_revisions.create!(
      html: html || "<article><h1>#{topic}</h1><section><h2>Idea</h2><p>Notes.</p></section></article>",
      exercises: exercises
    )
    lesson.update!(
      current_revision: revision,
      reference_html: reference_html || "<article><h1>#{topic} reference</h1><section><h2>Remember</h2><p>Notes.</p></section></article>"
    )
    lesson.share! if shared
    lesson
  end
end
