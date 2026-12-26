class Course::Overview
  attr_reader :course

  def initialize(course, user: course.user, clock: StudyClock.new(user))
    @course = course
    @user = user
    @clock = clock
    @course.sync_learning_path! unless @course.learning_path
  end

  def learning_path = @learning_path ||= course.learning_path

  # This course's part of the student's path: learned, today, and what is ahead.
  def study_path = @study_path ||= StudyPath.new(user, clock: clock, course: course)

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

  # Digest of everything the study-plan frame can show changing while a plan is
  # being prepared: the learning path's status, updated_at and error, plus how
  # many sessions and materials back it. The signature endpoint feeds plucked
  # rows into the same function so the two cannot drift.
  def self.study_plan_signature_for(status:, updated_at:, error_message:, sessions_count:, materials_count:)
    Digest::SHA256.hexdigest([ status.to_s, updated_at&.iso8601(6), error_message.to_s, sessions_count.to_i, materials_count.to_i ].join("|"))
  end

  def study_plan_signature
    path = learning_path
    self.class.study_plan_signature_for(
      status: path&.status,
      updated_at: path&.updated_at,
      error_message: path&.error_message,
      sessions_count: @sessions ? @sessions.size : (path ? path.study_sessions.size : 0),
      materials_count: @materials ? @materials.size : course.materials.size
    )
  end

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

  # The lessons the plan built from a file, matched on the file name the plan cites.
  def lessons_from(material) = lessons_by_source.fetch(source_key(material.display_name), [])

  def today = clock.today

  private
    attr_reader :user, :clock

    def source_key(name) = name.to_s.downcase.tr("-_", "  ").squish

    # Index the plan's cited sources once so each material lookup does not rescan
    # every session. A session is listed once per source name, in plan order.
    # The materials frame only needs counts (any?/size), so this plucks just
    # (id, position, scheduled_on) and derives sources from the path's
    # milestones instead of loading full session records with their lesson
    # cards. Ordering replicates StudySession#plan_position exactly, and the
    # returned sessions are in-memory records carrying those three columns.
    def lessons_by_source
      @lessons_by_source ||= begin
        path = learning_path
        return {} unless path

        milestones = path.milestones
        path.study_sessions.pluck(:id, :position, :scheduled_on)
          .sort_by { |id, position, scheduled_on| [ scheduled_on || Date.new(9999), position, id ] }
          .each_with_object({}) do |(id, position, scheduled_on), index|
            session = StudySession.new(id: id, learning_path: path, position: position, scheduled_on: scheduled_on)
            Array(milestones[position]&.[]("sources")).map { |source| source_key(source) }.uniq.each do |name|
              (index[name] ||= []) << session
            end
          end
      end
    end
end
