# One student's clock: the time and date in their study timezone, and which part
# of the term a day falls in. Build one per request or job (Current.study_clock
# in requests) and pass it to read models, so a request agrees with itself.
#
# The phase comes from the ExamPeriod current on +today+, the active one or the
# next one scheduled. Asking about another day uses that same period.
class StudyClock
  UNSET = Object.new.freeze
  private_constant :UNSET

  attr_reader :user, :now, :today

  def initialize(user, now: Time.current, today: nil, exam_period: UNSET)
    @user = user
    @now = now.in_time_zone(zone)
    @today = today || @now.to_date
    @exam_period = exam_period unless exam_period.equal?(UNSET)
  end

  def zone = @zone ||= Time.find_zone!(user.study_timezone)

  # The local date of a stored time, in the student's study timezone.
  def date_of(time) = time.in_time_zone(zone).to_date

  # The first instant of a local date, for queries on stored times.
  def start_of(date) = date.in_time_zone(zone)

  def time_of_day
    case now.hour
    when 5..11 then :morning
    when 12..17 then :afternoon
    when 18..21 then :evening
    else :night
    end
  end

  def exam_period
    return @exam_period if defined?(@exam_period)

    @exam_period = ExamPeriod.current_for(user, on: today)
  end

  # :semester, :exam_period or :break for a day, read from the current period.
  def phase(on = today)
    return :semester unless exam_period
    return :exam_period if exam_period.during_exam_period?(on)
    return :break if exam_period.during_break?(on)

    :semester
  end

  def exam_period? = phase == :exam_period

  def break? = phase == :break

  # Classes and their reminders are off from the period start through the break.
  def classes_paused?(on = today) = phase(on) != :semester

  # A course with no final stays out of the plan until the break ends.
  def course_paused?(course, on: today) = exam_period&.paused_course?(course, on: on) || false
end
