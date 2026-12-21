class MarkStuckCourseworkUpdatesAsErrored < ActiveRecord::Migration[8.1]
  # Automatic updates that published milestones but never applied were stuck:
  # pending_automatic_update? treated them as outstanding forever, freezing
  # later automatic syncs. Mark them retryable instead of silently ready.
  def up
    execute <<~SQL.squish
      UPDATE coursework_updates
      SET status = 'error',
          error_message = 'Something went wrong while Nova was preparing this. Please retry.',
          updated_at = CURRENT_TIMESTAMP
      WHERE automatic = TRUE
        AND status = 'ready'
        AND applied_at IS NULL
    SQL
  end

  def down
    # The pre-recovery state cannot be distinguished from a real failure.
  end
end
