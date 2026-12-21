# How far a course's LearningPath has come: the lesson total, how many are
# completed, the minutes remaining, the next topic in plan order (unscheduled
# topics last), the course's study state and its next exam.
#
# Read one course from sessions already loaded with Progress.of (the course
# page), or many courses at once with Progress.for_courses, which counts in SQL
# (Today and the courses index). Both answer the same questions the same way.
class Progress
  attr_reader :course, :total, :completed, :minutes_remaining, :next_session, :next_exam

  def self.of(course, sessions:, has_materials:, exams:, today:)
    unfinished = sessions.reject(&:completed?)
    new(
      course: course,
      total: sessions.size,
      completed: sessions.size - unfinished.size,
      minutes_remaining: unfinished.sum(&:minutes),
      next_session: unfinished.min_by(&:plan_position),
      has_materials: has_materials,
      next_exam: exams.select { |exam| exam.date >= today }.min_by { |exam| [ exam.date, exam.id ] }
    )
  end

  # Progress for each course, keyed by course. Preload each course's
  # learning_path; the rest takes four queries whatever the number of courses.
  def self.for_courses(courses, today:)
    courses = courses.to_a
    return {} if courses.empty?

    path_ids = courses.filter_map { |course| course.learning_path&.id }
    counts = session_counts(path_ids)
    next_sessions = next_sessions(path_ids)
    material_course_ids = Material.where(course: courses).distinct.pluck(:course_id).to_set
    next_exams = Exam.where(course: courses, date: today..).order(:date, :id).group_by(&:course_id).transform_values(&:first)

    courses.to_h do |course|
      path_id = course.learning_path&.id
      total, completed, minutes = counts.fetch(path_id, [ 0, 0, 0 ])
      progress = new(
        course: course,
        total: total,
        completed: completed,
        minutes_remaining: minutes,
        next_session: next_sessions[path_id],
        has_materials: material_course_ids.include?(course.id),
        next_exam: next_exams[course.id]
      )
      [ course, progress ]
    end
  end

  def self.session_counts(path_ids)
    return {} if path_ids.empty?

    StudySession.where(learning_path_id: path_ids).group(:learning_path_id)
      .pluck(:learning_path_id, Arel.sql("COUNT(*)"), Arel.sql("COUNT(completed_at)"), Arel.sql("COALESCE(SUM(CASE WHEN completed_at IS NULL THEN minutes END), 0)"))
      .to_h { |path_id, total, completed, minutes| [ path_id, [ total, completed, minutes ] ] }
  end

  # The first unfinished session of each path in plan order, the same order as
  # StudySession#plan_position.
  def self.next_sessions(path_ids)
    return {} if path_ids.empty?

    ranked = StudySession.unfinished.where(learning_path_id: path_ids).select(
      "study_sessions.*",
      "ROW_NUMBER() OVER (PARTITION BY learning_path_id ORDER BY scheduled_on IS NULL, scheduled_on, position, id) AS plan_rank"
    )
    StudySession.from(ranked, :study_sessions).where("plan_rank = 1").index_by(&:learning_path_id)
  end
  private_class_method :session_counts, :next_sessions

  def initialize(course:, total:, completed:, minutes_remaining:, next_session:, has_materials:, next_exam:)
    @course = course
    @total = total
    @completed = completed
    @minutes_remaining = minutes_remaining
    @next_session = next_session
    @has_materials = has_materials
    @next_exam = next_exam
  end

  def remaining = total - completed

  def started? = completed.positive?

  def all_completed? = total.positive? && completed == total

  def percent = total.zero? ? 0 : (completed * 100.0 / total).round

  # Where the course stands, in the order the student needs to act on it.
  def state
    if course.learning_path&.error? then :error
    elsif course.path_preparing? then :preparing
    elsif all_completed? then :completed
    elsif total > completed then :active
    elsif @has_materials then :waiting
    else :needs_coursework
    end
  end
end
