# The "This week" card: one new entry a day, each from a different kind of record, so every
# weekday opens on something new. Earlier days of the week stay readable; later days are closed.
# Without a matching record, an entry falls back to how far the student has come.
class WeekCard
  Entry = Data.define(:day, :kind, :emoji, :eyebrow, :title, :body, :recall, :course)

  KINDS = %i[week recall distance needs_practice source demonstrated ahead].freeze
  UNSET = Object.new.freeze
  private_constant :UNSET

  def initialize(user, today:, course: nil, study_day: nil, recall: UNSET)
    @user = user
    @today = today
    @course = course
    @study_day = study_day
    @recall = recall
  end

  def monday = today.beginning_of_week

  def days = (monday..(monday + 6)).to_a

  # Missing records fall back to the same "how far you've come" entry, so keep it once:
  # the card rotates through varied content instead of repeating one fallback all week.
  def entries
    @entries ||= KINDS.each_with_index.filter_map do |kind, offset|
      day = monday + offset
      send(kind, day) || distance(day) unless day > today
    end.uniq { |entry| [entry.kind, entry.title, entry.body] }
  end

  # Hiding lasts the week it was hidden in; the card comes back the next Monday.
  def visible? = !hidden?

  def open?(day) = day <= today

  private
    attr_reader :user, :today, :course

    def hidden? = user.week_card_hidden_on.present? && user.week_card_hidden_on.between?(monday, monday + 6)

    def week(day)
      count, minutes = sessions.where(scheduled_on: day..(day + 6)).pick(Arel.sql("COUNT(*)"), Arel.sql("COALESCE(SUM(minutes), 0)"))
      entry(day, :week, "🗓️", "Your week", "#{count} #{"lesson".pluralize(count)}, about #{minutes} minutes", "Miss one and the plan moves with you.")
    end

    def recall(day)
      recall = @recall.equal?(UNSET) ? (@study_day ? @study_day.recall : StudyDay.recall_for(user, today: today)) : @recall
      return unless recall && (course.nil? || recall.lesson.course == course)

      entry(day, :recall, "💭", "Do you remember?", recall.question, "From #{recall.lesson.title}", recall: recall)
    end

    def distance(day)
      total = total_done
      return if total.zero?

      before = sessions.where.not(completed_at: nil).where(completed_at: ...(day.in_time_zone(user.study_timezone) - 14.days)).count
      title = "#{total} #{"lesson".pluralize(total)} done#{" in #{course.name}" if course}"
      entry(day, :distance, "🧗", "How far you’ve come", title, "Two weeks ago it was #{before}.")
    end

    def total_done
      @total_done ||= sessions.where.not(completed_at: nil).count
    end

    def needs_practice(day)
      record = record("needs_practice") or return
      entry(day, :needs_practice, "🔧", "Worth another look", record.insight, record.course.name, course: record.course)
    end

    def demonstrated(day)
      record = record("demonstrated") or return
      entry(day, :demonstrated, "🌱", "You can do this now", record.insight, record.course.name)
    end

    def source(day)
      session = sessions.unfinished.includes(:learning_path).chronological.limit(20).find { |item| item.sources.any? } or return
      entry(day, :source, "📎", "From your files", session.sources.first, "Your next lesson on #{session.topic.downcase_first} comes from here.")
    end

    def ahead(day)
      count, minutes = sessions.unfinished.where(scheduled_on: (day + 1)..(day + 7)).pick(Arel.sql("COUNT(*)"), Arel.sql("COALESCE(SUM(minutes), 0)"))
      exam = Exam.where(course: course || user.courses).where(date: (day + 1)..).order(:date).first
      body = exam ? "#{exam.title} is #{(exam.date - day).to_i} #{"day".pluralize((exam.date - day).to_i)} away." : "No exams on the horizon."
      entry(day, :ahead, "🔭", "Next week", "#{count} #{"lesson".pluralize(count)}, about #{minutes} minutes", body)
    end

    def sessions = course ? StudySession.where(learning_path: course.learning_path) : user.study_sessions

    def record(kind)
      LearningRecord.active.includes(:course).where(kind: kind, course: course || user.courses).order(:id).last
    end

    def entry(day, kind, emoji, eyebrow, title, body, recall: nil, course: nil)
      Entry.new(day:, kind:, emoji:, eyebrow:, title:, body:, recall:, course:)
    end
end
