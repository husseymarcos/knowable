class LinkLessonRevisionHistory < ActiveRecord::Migration[8.1]
  def change
    add_reference :lesson_revisions, :previous_revision, foreign_key: { to_table: :lesson_revisions, on_delete: :nullify }
  end
end
