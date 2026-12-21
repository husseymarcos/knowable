class StudySchedule::Planner
  FAR_FUTURE = 365

  def initialize(schedule, sessions)
    @schedule = schedule
    @user = schedule.user
    @clock = schedule.clock
    @today = @clock.today
    @sessions = sessions
    @exam_period = @clock.exam_period
    @exam_mode = @clock.exam_period?
    @break = @clock.break?
    @study_days = exam_mode? ? (0..6).to_set : @user.study_days.to_set
    @daily_minutes = exam_mode? ? @exam_period.daily_minutes : @user.study_minutes
    @paused_course_ids = exam_mode? ? @exam_period.paused_course_ids.to_set : Set.new
    @used_minutes = Hash.new(0)
    @next_dates = Hash.new(@today)
    @blocked_paths = Set.new
  end

  def assignments
    completed_sessions.each { |session| @used_minutes[completed_on(session)] += session.minutes }
    return unschedule_pending if break?

    calculate_rankings
    changes = assign(pending_sessions.reject { |session| paused?(session) }.sort_by { |session| rank(session) })
    changes + unschedule_paused
  end

  private
    def exam_mode? = @exam_mode
    def break? = @break

    def pending_sessions = @pending_sessions ||= @sessions.reject(&:completed?)
    def completed_sessions = @completed_sessions ||= @sessions.select(&:completed?)

    def completed_on(session)
      @clock.date_of(session.completed_at)
    end

    def calculate_rankings
      deadlines = {}
      @deadlines = pending_sessions.to_h do |session|
        key = [ session.learning_path_id, session.position, review?(session) ]
        [ session.id, deadlines.fetch(key) { deadlines[key] = @schedule.deadline_for(session, on: @today) } ]
      end
      @class_dates = pending_sessions.uniq(&:learning_path_id).to_h { |session| [session.learning_path_id, class_preparation_date(session)] }
      @positions = positions_by_path
      @priority_paths = priority_path_ids
    end

    def positions_by_path
      pending_sessions.reject { |session| review?(session) }
        .group_by(&:learning_path_id)
        .transform_values { |sessions| sessions.map(&:position) }
    end

    def priority_path_ids
      pending_sessions.select { |session| session.position == session.learning_path.priority_position }
        .map(&:learning_path_id).to_set
    end

    def assign(queue)
      changes = []
      until queue.empty?
        session = dequeue(queue)
        date = next_date_for(session)
        changes << [ session, date ] unless session.scheduled_on == date
        place(session, date)
      end
      changes
    end

    def dequeue(queue)
      index = queue.index { |session| review?(session) || next_in_path?(session) }
      session = queue.delete_at(index)
      advance(session)
      session
    end

    def next_in_path?(session)
      @positions.fetch(session.learning_path_id).first == session.position
    end

    def advance(session)
      @positions.fetch(session.learning_path_id).shift unless review?(session)
    end

    def next_date_for(session)
      limit = exam_mode? ? [ deadline(session), @exam_period.ends_on ].min : deadline(session)
      date = [ @today, session.not_before || @today, start_date_for(session) ].max
      date += 1 while date < limit && !available?(date, session)
      return if date >= limit || blocked?(session)

      date
    end

    def start_date_for(session)
      review?(session) ? @today : @next_dates[session.learning_path_id]
    end

    def available?(date, session)
      return false if break_date?(date)
      return false if exam_mode? && !date.between?(@exam_period.starts_on, @exam_period.ends_on - 1)
      return false if exam_mode? && light_day?(date) && !review?(session)
      # An exam day holds no study for the course sitting that exam.
      return false if exam_mode? && exam_day_for?(session, date)
      return false unless @study_days.include?(date.wday)

      @used_minutes[date] + session.minutes <= @daily_minutes
    end

    def break_date?(date)
      @exam_period.present? && @exam_period.during_break?(date)
    end

    def light_day?(date)
      exam_dates.include?(date + 1)
    end

    def exam_day_for?(session, date)
      session.learning_path.course.exams.any? { |exam| exam.date == date }
    end

    def exam_dates
      @exam_dates ||= Exam.joins(:course).where(courses: { user_id: @user.id }, date: @today..).pluck(:date).to_set
    end

    def paused?(session)
      @paused_course_ids.include?(session.learning_path.course_id)
    end

    def unschedule_pending
      unschedule_changes(pending_sessions)
    end

    def unschedule_paused
      unschedule_changes(pending_sessions.select { |session| paused?(session) })
    end

    def unschedule_changes(sessions)
      sessions.filter_map { |session| [ session, nil ] unless session.scheduled_on.nil? }
    end

    def blocked?(session)
      !review?(session) && @blocked_paths.include?(session.learning_path_id)
    end

    def place(session, date)
      if date
        @used_minutes[date] += session.minutes
        @next_dates[session.learning_path_id] = date unless review?(session)
      elsif !review?(session)
        @blocked_paths.add(session.learning_path_id)
      end
    end

    def deadline(session)
      @deadlines[session.id] || @today + FAR_FUTURE
    end

    def rank(session)
      [ deadline(session), prioritized?(session) ? 0 : 1, @class_dates[session.learning_path_id], session.position, session.learning_path_id, session.id ]
    end

    def prioritized?(session)
      focus = session.learning_path.priority_position
      focus && session.position <= focus && @priority_paths.include?(session.learning_path_id)
    end

    def class_preparation_date(session)
      return @today + FAR_FUTURE if exam_mode?

      starts_on = ClassMeetings.new(session.course, clock: @clock).next_date
      starts_on ? starts_on - 1 : @today + FAR_FUTURE
    end

    def review?(session) = session.purpose == "review"
end
