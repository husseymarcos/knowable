class Calendar::Month
  FILTERS = %w[topics exams classes].freeze

  attr_reader :today, :month, :days, :courses, :filter_course, :event_type,
    :selected_date, :exams_by_date, :topics_by_date,
    :summary_lessons, :summary_exams, :summary_minutes, :summary_classes,
    :exam_period, :previous_exam_period

  def initialize(user, params, clock: StudyClock.new(user))
    @user = user
    @clock = clock
    StudySchedule.new(user, clock: clock).refresh!
    @today = clock.today
    @month = requested_month(params[:month]) || @today.beginning_of_month
    @days = (@month.beginning_of_week..@month.end_of_month.end_of_week).to_a
    @courses = user.courses.includes(:exams).reverse_chronologically
    @filter_course = @courses.find_by(id: params[:course_id]) if params[:course_id].is_a?(String)
    @event_type = params[:event_type] if FILTERS.include?(params[:event_type])
    @selected_date = requested_date(params[:date]) || default_selected_date
    @exam_period = clock.exam_period
    @previous_exam_period = user.exam_periods.where("break_ends_on <= ?", @today).order(:starts_on).last
    load_events
  end

  # One row per course for the setup modal: its latest exam supplies the date,
  # and a missing final leaves the course paused until the break ends.
  def final_check_rows
    @final_check_rows ||= courses.map do |course|
      exam = exam_period ? exam_period.setup_exam_for(course) : course.exams.max_by { |item| [ item.date, item.id ] }
      paused = exam_period ? exam_period.paused_course_ids.include?(course.id) : exam.nil?
      { course: course, date: exam&.date, paused: paused }
    end
  end

  def exam_period_default_ends_on
    dates = final_check_rows.reject { |row| row[:paused] }.filter_map { |row| row[:date] }
    dates.any? ? dates.max + 1 : today + 7
  end

  def default_daily_minutes
    exam_period&.daily_minutes || previous_exam_period&.daily_minutes || 120
  end

  # Class meetings recur on the course's class days, so they exist only on the grid.
  def classes_by_date
    @classes_by_date ||= begin
      dates = days.index_with { [] }
      if event_type.nil? || event_type == "classes"
        class_courses.each do |course|
          ClassMeetings.new(course, clock: clock).dates(days).each { |date| dates[date] << course }
        end
      end
      dates
    end
  end

  private
    attr_reader :user, :clock

    def class_courses = filter_course ? [ filter_course ] : courses

    def load_events
      exams = Exam.includes(:course).where(course: calendar_courses, date: days.first..days.last).order(:date, :title)
      sessions = user.study_sessions.includes(learning_path: :course)
      sessions = sessions.where(learning_path: LearningPath.where(course: filter_course)) if filter_course
      sessions = sessions.where(scheduled_on: days.first..days.last).chronological

      # The header describes the month in scope, even while a type filter hides some events.
      month_sessions = sessions.select { |session| session.scheduled_on.between?(month, month.end_of_month) }
      @summary_lessons = month_sessions.size
      @summary_minutes = month_sessions.sum(&:minutes)
      @summary_exams = exams.count { |exam| exam.date.between?(month, month.end_of_month) }
      @summary_classes = class_courses.sum { |course| ClassMeetings.new(course, clock: clock).dates(month..month.end_of_month).size }

      exams = [] if event_type == "topics" || event_type == "classes"
      sessions = [] if event_type == "exams" || event_type == "classes"

      @exams_by_date = exams.group_by(&:date)
      @topics_by_date = sessions.group_by(&:scheduled_on)
    end

    def calendar_courses = filter_course || user.courses

    def default_selected_date
      month == today.beginning_of_month ? today : month
    end

    def requested_date(value)
      return unless value.is_a?(String) && value.match?(/\A\d{4}-\d{2}-\d{2}\z/)

      date = Date.iso8601(value)
      date if date.between?(month, month.end_of_month)
    rescue ArgumentError
      nil
    end

    def requested_month(value)
      return unless value.is_a?(String) && value.match?(/\A\d{4}-(0[1-9]|1[0-2])\z/)

      month = Date.iso8601("#{value}-01")
      month.beginning_of_month if month.year.between?(1, 9998)
    rescue ArgumentError
      nil
    end
end
