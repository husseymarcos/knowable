class CreateLessonSearchIndex < ActiveRecord::Migration[8.1]
  def up
    execute <<~SQL
      CREATE VIRTUAL TABLE IF NOT EXISTS lesson_searches USING fts5(
        lesson_id UNINDEXED,
        revision_id UNINDEXED,
        title,
        topic,
        course,
        headings,
        body,
        fuzzy,
        tokenize = 'unicode61 remove_diacritics 2'
      )
    SQL

    LessonSearch.rebuild_all!
  end

  def down
    execute "DROP TABLE IF EXISTS lesson_searches"
  end
end
