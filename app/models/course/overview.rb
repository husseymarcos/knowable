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
  def study_path = @study_path ||= StudyPath.new(user, clock: clock, course: course, sessions: sessions, exams: exams)

  def materials = @materials ||= course.materials.with_attached_file.reverse_chronologically.load

  def remaining_materials = course.user.plan.remaining_for(:materials, current: materials.size)

  def material_picker_data = Material::Intake.picker_data(course, remaining: remaining_materials)

  def sessions
    @sessions_loaded = true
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
  private_class_method :study_plan_signature_for

  def self.study_plan_signature_for_course(user:, course_id:)
    query = LearningPath.sanitize_sql_array([ <<~SQL.squish, course_id, user.id ])
      SELECT learning_paths.status, learning_paths.updated_at, learning_paths.error_message,
        (SELECT COUNT(*) FROM study_sessions WHERE study_sessions.learning_path_id = learning_paths.id) AS sessions_count,
        (SELECT COUNT(*) FROM materials WHERE materials.course_id = courses.id) AS materials_count
      FROM courses
      LEFT JOIN learning_paths ON learning_paths.course_id = courses.id
      WHERE courses.id = ? AND courses.user_id = ?
      LIMIT 1
    SQL
    row = LearningPath.connection.select_rows(query).first
    return unless row

    status, raw_updated_at, error_message, sessions_count, materials_count = row
    updated_at = LearningPath.cast_updated_at(raw_updated_at)
    study_plan_signature_for(status: status, updated_at: updated_at, error_message: error_message, sessions_count: sessions_count, materials_count: materials_count)
  end

  # Digest of everything the materials frame can show changing while a file
  # is in flight: each material's id, raw status and updated_at, how many
  # lessons cite it, and today (the week grouping rolls at local midnight).
  # A tile renders Queued/Processing for any in-flight status, so no
  # stale-effective component is needed. Rows are [id, status, updated_at]
  # triples and counts are keyed by material id, so the endpoint feeds both
  # from plucks while the view feeds them from the loaded materials.
  def self.materials_signature_for(rows, counts_by_material_id, today:)
    entries = rows.sort_by { |id, _status, _updated_at| id.to_i }.map do |id, status, updated_at|
      "#{id}:#{status}:#{updated_at&.iso8601(6)}:#{counts_by_material_id[id.to_i].to_i}"
    end
    Digest::SHA256.hexdigest(([ today.to_s ] + entries).join("|"))
  end
  private_class_method :materials_signature_for

  def self.materials_signature_for_course(user:, course_id:, today:)
    joined_rows = user.courses.where(id: course_id)
      .left_joins(materials: { file_attachment: :blob })
      .order("materials.id")
      .pluck("courses.id", "materials.id", "materials.status", "materials.updated_at", "active_storage_blobs.filename")
    return if joined_rows.empty?

    resolved_course_id = joined_rows.first.first
    material_rows = joined_rows.select { |_course_id, material_id, _status, _updated_at, _filename| material_id }
    rows = material_rows.map { |_course_id, id, status, updated_at, _filename| [ id, status, updated_at ] }

    positions_sql = "(SELECT group_concat(position, ',' ORDER BY position) " \
      "FROM study_sessions WHERE learning_path_id = learning_paths.id)"
    _path_id, milestones, positions_concat = LearningPath.where(course_id: resolved_course_id)
      .pluck(:id, :milestones, Arel.sql(positions_sql))
      .first || [ nil, nil, nil ]
    positions = positions_concat.to_s.split(",").map(&:to_i)
    counts_by_source = lessons_counts_by_source(milestones || [], positions)
    counts_by_material_id = material_rows.to_h do |_course_id, id, _status, _updated_at, filename|
      [ id, counts_by_source[source_key_for(Material.display_name_for(filename))] ]
    end

    materials_signature_for(rows, counts_by_material_id, today: today)
  end

  def self.source_key_for(name) = name.to_s.downcase.tr("-_", "  ").squish
  private_class_method :source_key_for

  # Lessons cited per source key: one per session whose milestone cites the
  # source. Positions are the sessions' plucked plan positions, so this
  # counts without loading session records.
  def self.lessons_counts_by_source(milestones, positions)
    positions.each_with_object(Hash.new(0)) do |position, counts|
      Array(milestones[position]&.[]("sources")).map { |source| source_key_for(source) }.uniq.each do |name|
        counts[name] += 1
      end
    end
  end
  private_class_method :lessons_counts_by_source

  def materials_signature
    counts = materials.to_h { |material| [ material.id, lessons_from(material).size ] }
    self.class.send(:materials_signature_for,
      materials.map { |material| [ material.id, material.status, material.updated_at ] },
      counts,
      today: today
    )
  end

  def study_plan_signature
    path = learning_path
    self.class.send(:study_plan_signature_for,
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

  def exam_period_pace(exam)
    period = exam_period
    return unless period

    period.pace_for(exam, on: today, sessions: loaded_sessions_for(exam))
  end

  # The topics an exam covers, in plan order. An exam without positions covers the whole course.
  def exam_topics(exam) = sessions.select { |session| exam.covers?(session) }

  # The lessons the plan built from a file, matched on the file name the plan cites.
  def lessons_from(material) = lessons_by_source.fetch(source_key(material.display_name), [])

  def today = clock.today

  private
    attr_reader :user, :clock

    def source_key(name) = self.class.send(:source_key_for, name)

    def loaded_sessions_for(exam)
      @sessions if @sessions_loaded && exam&.course_id == course.id
    end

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
        # Full course shows already loaded @sessions (identity/progress render
        # first) with exactly these columns; only the materials frame, which
        # builds a fresh Overview, needs the pluck.
        session_rows = if @sessions_loaded
          @sessions
        else
          path.study_sessions.pluck(:id, :position, :scheduled_on).map do |id, position, scheduled_on|
            StudySession.new(id: id, learning_path: path, position: position, scheduled_on: scheduled_on)
          end
        end
        session_rows
          .sort_by { |session| [ session.scheduled_on || Date.new(9999), session.position, session.id ] }
          .each_with_object({}) do |session, index|
            Array(milestones[session.position]&.[]("sources")).map { |source| source_key(source) }.uniq.each do |name|
              (index[name] ||= []) << session
            end
          end
      end
    end
end
