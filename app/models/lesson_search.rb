class LessonSearch
  TABLE = "lesson_searches"
  FUZZY_MIN_LENGTH = CommandSearch::FUZZY_MIN_LENGTH
  FUZZY_MAX_LENGTH = 40
  LIMIT = CommandSearch::LIMIT
  FIELD_WEIGHTS = [ *CommandSearch::FIELD_WEIGHTS.values, 1 ].freeze

  class << self
    def index(revision, search_fields: nil, replace: true)
      lesson = revision.lesson
      headings, body = search_fields || StudyDocument.search_fields(Nokogiri::HTML5.fragment(revision.html.to_s))
      topic = lesson.study_session.topic.to_s
      course = lesson.course.name.to_s
      title = lesson.title.to_s

      execute("DELETE FROM #{TABLE} WHERE rowid = ?", [ revision.id ]) if replace
      execute(
        "INSERT INTO #{TABLE}(rowid, lesson_id, revision_id, title, topic, course, headings, body, fuzzy) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
        [
          revision.id, lesson.id, revision.id, title, topic, course, headings, body,
          fuzzy_tokens(title, topic, course, headings, body)
        ]
      )
    end

    def remove(revision)
      execute("DELETE FROM #{TABLE} WHERE rowid = ?", [ revision.id ])
    end

    def rebuild_all!
      ApplicationRecord.transaction do
        execute("DELETE FROM #{TABLE}", [])
        Lesson.includes(:current_revision, study_session: { learning_path: :course })
          .where.not(current_revision_id: nil)
          .find_each do |lesson|
            index(lesson.current_revision, replace: false)
          end
      end
    end

    def search_ids(user, tokens, limit: LIMIT)
      return [] if tokens.empty?

      statement = <<~SQL
        SELECT lesson_searches.lesson_id
        FROM lesson_searches
        JOIN lessons ON lessons.id = lesson_searches.lesson_id
          AND lessons.current_revision_id = lesson_searches.revision_id
        JOIN study_sessions ON study_sessions.id = lessons.study_session_id
        JOIN learning_paths ON learning_paths.id = study_sessions.learning_path_id
        JOIN courses ON courses.id = learning_paths.course_id
        WHERE lesson_searches MATCH ?
          AND courses.user_id = ?
          AND lessons.status = ?
        ORDER BY bm25(lesson_searches, 0, 0, #{FIELD_WEIGHTS.join(', ')})
        LIMIT ?
      SQL

      execute(statement, [
        tokens.map { |token| token_expression(token) }.join(" AND "),
        user.id,
        Lesson.statuses.fetch(:ready),
        limit
      ]).map { |row| row.fetch("lesson_id").to_i }
    end

    private
      def token_expression(token)
        terms = [ "#{token}*" ]
        terms.concat(fuzzy_variants(token).map { |variant| %Q("#{variant}") })
        "(#{terms.uniq.join(' OR ')})"
      end

      def fuzzy_tokens(*texts)
        seen = {}
        CommandSearch.index_tokens(*texts).each do |token|
          length = token.length
          next unless length >= FUZZY_MIN_LENGTH && length <= FUZZY_MAX_LENGTH

          seen[token] = true
          index = 0
          while index < length
            seen["#{token.byteslice(0, index)}#{token.byteslice(index + 1, length - index - 1)}"] = true
            index += 1
          end
        end
        seen.keys.join(" ")
      end

      def fuzzy_variants(token)
        return [] unless token.length.between?(FUZZY_MIN_LENGTH, FUZZY_MAX_LENGTH)

        [ token, *(0...token.length).map { |index| token[0...index] + token[(index + 1)..] } ].uniq
      end

      def execute(sql, binds)
        ApplicationRecord.connection.raw_connection.execute(sql, binds)
      end
  end
end
