class Course::Overview
  attr_reader :course

  def initialize(course, user: course.user, clock: StudyClock.new(user))
    @course = course
    @user = user
    @clock = clock
    @course.sync_learning_path! unless @course.learning_path
  end

  def learning_path = @learning_path ||= course.learning_path

  def materials = @materials ||= course.materials.with_attached_file.reverse_chronologically.load

  def sessions
    @sessions ||= learning_path.ordered_sessions(learning_path.study_sessions.includes(:lesson_card).load)
  end

  def progress
    @progress ||= Progress.of(course, sessions: sessions, has_materials: materials.any?, exams: exams, today: today)
  end

  def next_session = progress.next_session

  def state = progress.state

  # A new course with nothing to plan from opens on a single prompt for coursework.
  def awaiting_coursework? = sessions.empty? && materials.empty? && state != :error

  def plan_preparing? = sessions.empty? && materials.any? && %i[preparing waiting].include?(state)

  def next_exam = progress.next_exam

  def exams = @exams ||= course.exams.order(:date, :id).to_a

  # The period covering today, or the one whose break is still running.
  def exam_period = clock.exam_period

  def exam_period_active? = clock.exam_period?

  # A course with no final stays out of the plan until the break ends.
  def exam_period_paused? = clock.course_paused?(course)

  # The next class that has not started, skipping an exam period and its break.
  def next_class_at = ClassMeetings.new(course, clock: clock).next_at

  # The next final that belongs to the active exam period.
  def exam_period_exam = exam_period&.active_final_for(course, on: today)

  # The shared pace calculation from the exam period plan.
  def exam_period_pace(exam) = exam_period&.pace_for(exam, on: today)

  # The topics an exam covers, in plan order. An exam without positions covers the whole course.
  def exam_topics(exam) = sessions.select { |session| exam.covers?(session) }

  # Upcoming lessons by the week they fall in; unscheduled ones come last.
  def weeks = sessions.reject(&:completed?).group_by { |session| session.scheduled_on&.beginning_of_week }

  def completed_sessions = sessions.select(&:completed?)

  # The lessons the plan built from a file, matched on the file name the plan cites.
  def lessons_from(material) = lessons_by_source.fetch(source_key(material.display_name), [])

  def today = clock.today

  private
    attr_reader :user, :clock

    def source_key(name) = name.to_s.downcase.tr("-_", "  ").squish

    # Index the plan's cited sources once so each material lookup does not rescan
    # every session. A session is listed once per source name, in plan order.
    def lessons_by_source
      @lessons_by_source ||= sessions.each_with_object({}) do |session, index|
        session.sources.map { |source| source_key(source) }.uniq.each do |name|
          (index[name] ||= []) << session
        end
      end
    end
end
