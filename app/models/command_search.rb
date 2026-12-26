class CommandSearch
  LIMIT = 8
  FUZZY_MIN_LENGTH = 5
  STOP_WORDS = %w[a an the of in on to for and is what how de del la las el los en un una y que como].freeze
  STOP_WORDS_SET = STOP_WORDS.to_set.freeze
  FIELD_WEIGHTS = { title: 10, topic: 8, course: 2, headings: 5, body: 1 }.freeze
  Match = Data.define(:lesson, :excerpt, :anchor, :score)

  def self.normalize(text)
    str = text.to_s
    unless str.ascii_only?
      cache = {}
      str = str.gsub(/[^\x00-\x7F]+/) { |chunk| cache[chunk] ||= I18n.transliterate(chunk) }
    end
    str.downcase(:ascii).scan(/[a-z0-9]+/).join(" ")
  end

  def self.index_tokens(*texts)
    seen = {}
    cache = {}
    texts.each do |text|
      str = text.to_s
      str = str.gsub(/[^\x00-\x7F]+/) { |chunk| cache[chunk] ||= I18n.transliterate(chunk) } unless str.ascii_only?
      str.downcase(:ascii).scan(/[a-z0-9]+/) do |token|
        seen[token] = true unless STOP_WORDS_SET.include?(token)
      end
    end
    seen.keys
  end

  attr_reader :query

  def initialize(user, query)
    @user = user
    @query = query.to_s.strip.first(120)
    words = self.class.normalize(@query).split.uniq
    @tokens = ((words - STOP_WORDS).presence || words).first(LIMIT)
    @qualities = @tokens.to_h { |token| [ token, {} ] }
  end

  def courses
    return @user.courses.select(:id, :name, :emoji).reverse_chronologically.limit(4).to_a if query.blank?

    available = @user.courses.select(:id, :name, :emoji).reverse_chronologically.to_a

    available.filter_map do |course|
      score = score_fields([ [ course.name, FIELD_WEIGHTS.fetch(:topic) ] ])
      [ course, score ] if score
    end.sort_by { |_, score| -score }.first(LIMIT).map(&:first)
  end

  def lessons
    return recent_matches if query.blank?

    ranked_lessons.map { |lesson, document, score| match_for(lesson, document, score) }
  end

  def matches?(text)
    query.blank? || score_fields([ [ text, 1 ] ]).present?
  end

  private
    def recent_matches
      searchable_lessons(revision: false).limit(5).map { |lesson| Match.new(lesson:, excerpt: nil, anchor: nil, score: 0) }
    end

    def ranked_lessons
      candidates = candidate_lessons.to_a
      documents = search_documents_for(candidates)

      candidates.filter_map do |lesson|
        document = documents.fetch(lesson)
        score = score_words([
          [ words(lesson.title), FIELD_WEIGHTS.fetch(:title) ],
          [ words(lesson.study_session.topic), FIELD_WEIGHTS.fetch(:topic) ],
          [ words(lesson.course.name), FIELD_WEIGHTS.fetch(:course) ],
          [ document.fetch(:heading_words), FIELD_WEIGHTS.fetch(:headings) ],
          [ document.fetch(:words), FIELD_WEIGHTS.fetch(:body) ]
        ])
        [ lesson, document, score ] if score
      end.sort_by { |_, _, score| -score }.first(LIMIT)
    end

    def match_for(lesson, document, score)
      best = best_section(document)
      section_matched = best && best[2].positive?
      text = section_matched ? best[0] : document.fetch(:text)
      terms = section_matched ? document.fetch(:section_terms)[best[1]] : document.fetch(:text_terms)
      Match.new(
        lesson: lesson,
        excerpt: excerpt(text, terms:),
        anchor: ("lesson-section-#{best[1]}" if section_matched),
        score: score
      )
    end

    def best_section(document)
      document.fetch(:sections).each_with_index.map do |text, index|
        [ text, index, score_words([ [ document.fetch(:section_words)[index], 1 ] ], require_all: false) ]
      end.max_by { |_, _, section_score| section_score }
    end

    def candidate_lessons
      ids = LessonSearch.search_ids(@user, @tokens, limit: LIMIT)
      return Lesson.none if ids.empty?

      searchable_lessons.where(id: ids).in_order_of(:id, ids)
    end

    # Recent (blank-query) results render only title, minutes, and course, so
    # their revision HTML stays unloaded; ranked matches need it preloaded.
    def searchable_lessons(revision: true)
      preloads = [ study_session: { learning_path: :course } ]
      preloads.unshift(:current_revision) if revision
      @user.lessons.select(:id, :title, :status, :study_session_id, :current_revision_id, :updated_at)
        .ready.where.not(current_revision_id: nil)
        .includes(preloads)
        .order(updated_at: :desc)
    end

    def search_document(revision)
      Rails.cache.fetch([ "lesson-search-v3", revision.cache_key_with_version ], expires_in: 7.days) do
        compute_search_document(revision)
      end
    end

    # One read_multi for all candidates (vs a fetch per candidate, each a
    # SolidCache trip in production); misses are computed from the already
    # included current_revision and batched into one write_multi. Values are
    # always 7-key Hashes, so key? harmlessly distinguishes hit from miss.
    def search_documents_for(lessons)
      return {} if lessons.empty?

      keys = lessons.to_h do |lesson|
        [ lesson, ActiveSupport::Cache.expand_cache_key([ "lesson-search-v3", lesson.current_revision.cache_key_with_version ]) ]
      end
      cached = Rails.cache.read_multi(*keys.values)
      documents = {}
      writes = {}

      keys.each do |lesson, key|
        if cached.key?(key)
          documents[lesson] = cached[key]
        else
          document = compute_search_document(lesson.current_revision)
          documents[lesson] = document
          writes[key] = document
        end
      end
      Rails.cache.write_multi(writes, expires_in: 7.days) if writes.any?

      documents
    end

    def compute_search_document(revision)
      structure = StudyDocument.read_persisted(revision.html)
      sections = structure.sections.map(&:text)
      {
        sections: sections,
        text: structure.text,
        section_words: sections.map { |text| words(text) },
        section_terms: sections.map { |text| excerpt_terms(text) },
        text_terms: excerpt_terms(structure.text),
        heading_words: words(structure.headings),
        words: words(structure.text)
      }
    end

    def excerpt_terms(text)
      text.split.map { |word| self.class.normalize(word) }
    end

    def words(text) = self.class.normalize(text).split.uniq

    def score_fields(fields, require_all: true)
      score_words(fields.map { |text, weight| [ words(text), weight ] }, require_all: require_all)
    end

    def score_words(fields, require_all: true)
      fields = fields.sort_by { |_, weight| -weight }
      scores = @tokens.map do |token|
        best = 0
        fields.each do |field_words, weight|
          break if best >= 3 * weight

          best = [ best, field_quality(token, field_words) * weight ].max
        end
        return if require_all && best.zero?

        best
      end
      return if require_all && scores.empty?

      scores.sum
    end

    def excerpt(text, terms:)
      tokens = text.split
      index = terms.index { |term| @tokens.any? { |token| quality(token, term).positive? } } || 0
      start = [ index - 5, 0 ].max
      slice = tokens.drop(start).first(26).join(" ").truncate(180)
      "#{'… ' if start.positive?}#{slice}#{' …' if tokens.length > start + 26}"
    end

    def field_quality(token, field_words)
      return 3 if field_words.include?(token)

      best = 0
      field_words.each do |word|
        score = quality(token, word)
        return score if score == 3

        best = score if score > best
      end
      best
    end

    def quality(token, word)
      @qualities.fetch(token).fetch(word) do
        @qualities.fetch(token)[word] = uncached_quality(token, word)
      end
    end

    def uncached_quality(token, word)
      return 3 if token == word
      return 2 if token.length >= 2 && word.start_with?(token)
      return 0 unless token.length >= FUZZY_MIN_LENGTH && (token.length - word.length).abs <= 1

      index = 0
      limit = [ token.length, word.length ].min
      index += 1 while index < limit && token.getbyte(index) == word.getbyte(index)
      return 1 if token[(index + 1)..] == word[(index + 1)..] || token[index..] == word[(index + 1)..] || token[(index + 1)..] == word[index..]

      0
    end
end
