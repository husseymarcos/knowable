class StudySchedule::DateWriter
  BATCH_SIZE = 200
  def initialize(assignments)
    @assignments = assignments
  end

  def save!
    return if @assignments.empty?

    now = Time.current
    @assignments.each_slice(BATCH_SIZE) { |batch| write(batch, now) }
  end

  private
    def write(batch, now)
      records = batch.map { |session, date| [ session, date, history_for(session, date, now) ] }
      update_all(records, now)
      sync(records, now)
    end

    def update_all(records, now)
      scheduled_on = +"CASE id"
      schedule_history = +"CASE id"
      scheduled_binds = []
      history_binds = []
      ids = []

      records.each do |session, date, history|
        scheduled_on << " WHEN ? THEN ?"
        schedule_history << " WHEN ? THEN ?"
        ids << "?"
        scheduled_binds.push(session.id, date)
        history_binds.push(session.id, JSON.generate(history))
      end
      scheduled_on << " END"
      schedule_history << " END"

      sql = <<~SQL.squish
        UPDATE #{StudySession.quoted_table_name}
        SET scheduled_on = #{scheduled_on},
            schedule_history = #{schedule_history},
            updated_at = ?
        WHERE id IN (#{ids.join(',')})
      SQL
      binds = scheduled_binds + history_binds + [ now ] + records.map { |session, _| session.id }
      StudySession.connection.execute(StudySession.sanitize_sql([ sql, *binds ]))
    end

    def history_for(session, date, now)
      session.schedule_history + [ StudySession::History.entry(from: session.scheduled_on, to: date, at: now) ]
    end

    def sync(records, now)
      records.each do |session, date, history|
        session.write_attribute(:scheduled_on, date)
        session.write_attribute(:schedule_history, history)
        session.write_attribute(:updated_at, now)
        session.clear_attribute_changes(%w[scheduled_on schedule_history updated_at])
      end
    end
end
