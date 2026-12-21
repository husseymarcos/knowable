# The morning plan and the evening-before nudge for an active exam period.
# It owns the copy and the eligibility rules so the scan and delivery jobs agree.
class ExamPeriod::Reminder
  KINDS = %w[morning exam_eve].freeze
  MORNING_HOUR = 8
  EXAM_EVE_HOUR = 19

  attr_reader :user, :kind, :on

  def initialize(user, kind:, on:)
    @user = user
    @kind = kind.to_s
    @on = on
  end

  def deliverable?
    return false unless KINDS.include?(kind) && period
    return false if clock.break?

    morning? ? clock.exam_period? && today_plan? : exams_tomorrow.any?
  end

  def title
    I18n.t(morning? ? "study.exam_period.reminders.morning_title" : "study.exam_period.reminders.exam_eve_title", locale: locale)
  end

  def body
    morning? ? morning_body : exam_eve_body
  end

  def url = "/home"

  def tag = "exam-period-#{kind}-#{on.iso8601}"

  def ttl = 12.hours.to_i

  def period = clock.exam_period

  private
    def clock = @clock ||= StudyClock.new(user, today: on)

    def morning? = kind == "morning"

    def today_plan?
      minutes_today.positive? || next_exam.present?
    end

    def minutes_today = @minutes_today ||= user.study_sessions.where(scheduled_on: on).sum(:minutes)

    # The next final still inside this period, nearest first.
    def next_exam
      return @next_exam if defined?(@next_exam)

      @next_exam = period_exams.find { |exam| exam.date >= on }
    end

    def exams_tomorrow = @exams_tomorrow ||= period_exams.select { |exam| exam.date == on + 1 }

    def period_exams
      @period_exams ||= period.exams_in_period
    end

    def morning_body
      parts = [ minutes_today.positive? ? I18n.t("study.exam_period.reminders.morning_plan", duration: duration_label(minutes_today), locale: locale) : I18n.t("study.exam_period.reminders.no_lessons", locale: locale) ]
      if next_exam
        days = (next_exam.date - on).to_i
        parts << if days.zero?
          I18n.t("study.exam_period.reminders.exam_today", exam: next_exam.title, locale: locale)
        else
          I18n.t("study.exam_period.reminders.exam_on", exam: next_exam.title, count: days, locale: locale)
        end
      end
      parts.join(" · ")
    end

    def exam_eve_body
      I18n.t("study.exam_period.reminders.exam_eve_body", exams: exams_tomorrow.map(&:title).to_sentence, locale: locale)
    end

    def duration_label(minutes)
      hours, remainder = minutes.divmod(60)
      return "#{hours}h" if remainder.zero?
      return "#{remainder}m" if hours.zero?

      "#{hours}h #{remainder}m"
    end

    # The final's course language, so the nudge matches the course it is about.
    def locale
      language = (next_exam || exams_tomorrow.first)&.course&.language
      Course::LANGUAGES.value?(language) ? language : :en
    end
end
