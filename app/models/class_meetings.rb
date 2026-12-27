# When a course's classes meet: its class days at its class time, in the
# student's study timezone. Days inside an exam period or its break never have a
# meeting, so Today, the Calendar, the course page, reminders and the study plan
# agree on when the next class is.
class ClassMeetings
  SEARCH_DAYS = 7

  attr_reader :course, :clock

  def initialize(course, clock:)
    @course = course
    @clock = clock
  end

  # A course meets only once it has both class days and a class time.
  def scheduled? = course.class_time.present? && course.class_days.any?

  def on?(date) = scheduled? && class_day?(date)

  def dates(range) = range.select { |date| on?(date) }

  def starts_at(date)
    self.class.local_start(date, course.class_time, clock.zone)
  end

  def self.local_start(date, class_time, zone)
    hour, minute = class_time.split(":").map(&:to_i)
    zone.local(date.year, date.month, date.day, hour, minute)
  end

  # The next meeting that has not started yet, within a week of +from+. While
  # classes are paused there is no next class, even one just after the break.
  def next_at(from: clock.now)
    date = clock.date_of(from)
    return unless scheduled? && !clock.classes_paused?(date)

    (0..SEARCH_DAYS).each do |offset|
      day = date + offset
      next unless on?(day)

      time = starts_at(day)
      return time if time > from
    end
    nil
  end

  # The day of the next class the plan ranks courses by, from the class days as
  # written: the planner handles an exam period itself. Today counts only while
  # its class has not started; without a class time, the next class day after
  # today counts.
  def next_date
    (0..SEARCH_DAYS).map { |offset| clock.today + offset }.find do |day|
      course.class_days.include?(day.wday) && (day > clock.today || (scheduled? && starts_at(day) > clock.now))
    end
  end

  private
    def class_day?(date) = course.class_days.include?(date.wday) && !clock.classes_paused?(date)
end
