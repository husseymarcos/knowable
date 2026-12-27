class Lesson < ApplicationRecord
  include Generatable
  self.generation_queue = :background
  include Localizable
  belongs_to :study_session
  belongs_to :current_revision, class_name: "LessonRevision", optional: true
  before_destroy :clear_current_revision, prepend: true
  after_update :reindex_current_revision_for_search, if: -> { saved_change_to_title? && current_revision_id.present? }
  after_update_commit :broadcast_generation_update, if: -> { saved_change_to_status? && ready? }
  has_many :exercise_reveals, dependent: :destroy
  has_many :attempts, dependent: :destroy
  has_many :nova_messages, dependent: :destroy
  has_many :lesson_revisions, dependent: :destroy
  enum :status, { pending: "pending", generating: "generating", ready: "ready", error: "error" }, validate: true
  delegate :course, to: :study_session
  validates :study_session_id, uniqueness: true

  def shared? = shared_at.present?
  def share! = update!(share_token: share_token.presence || SecureRandom.base58(32), shared_at: Time.current)
  def unshare! = update!(shared_at: nil)

  def generate!
    return if ready?

    run!(:generating) do
      started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      queue_wait_ms = created_at ? ((Time.current - created_at) * 1000.0).round(1) : nil

      session = StudySession.eager_load(learning_path: { course: :user }).find(study_session_id)
      association(:study_session).target = session
      path = session.learning_path
      notes = path.source_notes
      course_language = path.course.language
      assessments = path.course.assessment_context(session)
      records = learning_context(path.course)
      context_done_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      usage = {}
      result = ActiveSupport::Notifications.subscribed(
        ->(_name, _start, _finish, _id, payload) { usage[:input_tokens] = payload[:input_tokens]; usage[:output_tokens] = payload[:output_tokens] },
        "chat.ai_client"
      ) do
        Ai::Teaching.lesson(
          language: course_language,
          topic: title,
          notes: notes,
          assessments: assessments,
          records: records
        )
      end
      llm_done_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      timings = publish_lesson!(result, session, path, notes, course_language)
      finished_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      log_generation_timings(
        queue_wait_ms: queue_wait_ms,
        context_ms: elapsed_ms(started_at, context_done_at),
        llm_ms: elapsed_ms(context_done_at, llm_done_at),
        validate_ms: timings[:validate_ms],
        publish_ms: timings[:publish_ms],
        total_ms: elapsed_ms(started_at, finished_at),
        html_bytes: timings[:html_bytes],
        ref_bytes: timings[:ref_bytes],
        input_tokens: usage[:input_tokens],
        output_tokens: usage[:output_tokens]
      )
    end
  end

  def citation_references
    @citation_references ||= SourceCitations.lookup(course, Array(source_references))
  end

  # { filename => material_id } for the reader cache key, without loading the
  # materials. Memoized like citation_references so the body, the reference
  # sheet and any repeat helper call in one request pay the one ids query once;
  # derived from the full references when those were already loaded.
  def citation_reference_ids
    @citation_reference_ids ||= begin
      if instance_variable_defined?(:@citation_references) && @citation_references
        @citation_references.transform_values(&:id)
      else
        SourceCitations.lookup_ids(course, Array(source_references))
      end
    end
  end

  def revise_section!(base_revision:, section_index:, html:, reason:)
    with_lock do
      raise "This lesson changed while Nova was working. Ask again on the current version." if current_revision_id != base_revision.id

      revised = document.revise_section(section_index, html)
      record_revision!(html: revised.html, exercises: current_revision.exercises, reason: reason.first(200), previous_revision: current_revision)
    end
  end

  def undo!
    with_lock do
      previous = current_revision.previous_revision
      if previous
        update!(current_revision: previous)
        LessonSearch.index(previous)
      end
    end
  end

  def document
    html = current_revision.html
    if @document.nil? || @document_html != html
      @document = HtmlDocument.read_persisted(html)
      @document_html = html.dup.freeze
    end
    @document
  end

  RECALL_LESSONS = 12

  # What Nova can bring back while the student reads: terms explained earlier in this
  # lesson, and terms from the lessons of this course they already finished.
  def recall_ideas
    own = recall_entries(self)
    earlier = Lesson.ready.joins(:study_session)
      .where(study_sessions: { learning_path_id: study_session.learning_path_id }).where.not(id: id).where.not(study_sessions: { completed_at: nil })
      .order("study_sessions.completed_at DESC").limit(RECALL_LESSONS)
      .pluck(:id, :title, :current_revision_id)
    revision_stubs = LessonRevision.where(id: earlier.filter_map { |_, _, revision_id| revision_id })
      .select(:id, :updated_at).index_by(&:id)

    entries_by_revision_id = bulk_cached_recall_entries(revision_stubs.values)
    from_earlier = earlier.flat_map do |lesson_id, title, revision_id|
      stub = revision_stubs[revision_id] or next []
      (entries_by_revision_id[stub.id] || []).map do |entry|
        entry = entry.symbolize_keys
        { term: entry[:term], meaning: entry[:meaning], section: entry[:section], source: entry[:heading].presence || title, lesson_id: lesson_id }
      end
    end
    own + from_earlier.uniq { |entry| entry[:term].downcase }
  end

  def reference_document
    html = reference_html
    if @reference_document.nil? || @reference_document_html != html
      @reference_document = HtmlDocument.read_persisted(html)
      @reference_document_html = html.dup.freeze
    end
    @reference_document
  end

  private
    def recall_entries(lesson)
      sections = lesson.document.sections
      lesson.document.ideas.map do |idea|
        { term: idea.term, meaning: idea.meaning, section: idea.section, source: sections[idea.section]&.heading.presence || lesson.title, lesson_id: lesson.id }
      end
    end

    # Only what the revision itself says: the title fallback and lesson id are
    # assembled fresh on every read, so a rename or repoint never serves stale.
    # One read_multi for all earlier revisions (vs a fetch per revision, each a
    # SolidCache trip in production); misses alone batch-load their HTML in one
    # query and write_multi. key? distinguishes a miss from a cached [] (a
    # revision with no terms), which must not reload on every open.
    def bulk_cached_recall_entries(stubs)
      return {} if stubs.empty?

      keys = stubs.to_h { |stub| [ stub, recall_cache_key(stub) ] }
      cached = Rails.cache.read_multi(*keys.values)
      entries_by_revision_id = {}
      misses = []

      keys.each do |stub, key|
        if cached.key?(key)
          entries_by_revision_id[stub.id] = cached[key]
        else
          misses << stub
        end
      end
      return entries_by_revision_id if misses.empty?

      full_by_id = LessonRevision.where(id: misses.map(&:id)).select(:id, :html).index_by(&:id)
      writes = {}

      misses.each do |stub|
        full = full_by_id[stub.id]
        next unless full

        entries = compute_recall_entries(full.html)
        entries_by_revision_id[stub.id] = entries
        writes[keys[stub]] = entries
      end
      Rails.cache.write_multi(writes, expires_in: 7.days) if writes.any?

      entries_by_revision_id
    end

    def recall_cache_key(revision_stub)
      ActiveSupport::Cache.expand_cache_key([ "lesson-recall-v1", revision_stub.cache_key_with_version ])
    end

    def compute_recall_entries(html)
      document = HtmlDocument.read_persisted(html)
      sections = document.sections
      document.ideas.map do |idea|
        { term: idea.term, meaning: idea.meaning, section: idea.section, heading: sections[idea.section]&.heading }
      end
    end

    # The student may have left the waiting card; both the card and the workspace notice update live.
    def broadcast_generation_update
      stream = [ course.user, :lesson_updates ]
      Turbo::StreamsChannel.broadcast_replace_to(stream, target: "lesson-generating-#{id}", partial: "lessons/generation_ready", locals: { lesson: self })
      Turbo::StreamsChannel.broadcast_replace_to(stream, target: "lesson-ready", partial: "lessons/ready_notice", locals: { lesson: self })
    end

    def generation_failed!
      Turbo::StreamsChannel.broadcast_replace_to([ course.user, :lesson_updates ], target: "lesson-generating-#{id}", partial: "lessons/generation_failed", locals: { lesson: self })
    end

    def publish_lesson!(result, session, path, notes, course_language)
      validate_started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      document = HtmlDocument.new(result.fetch("html"))
      reference = HtmlDocument.new(result.fetch("reference_html"))
      doc_html = document.html
      ref_html = reference.html
      doc_search_fields = document.search_fields
      publish_started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      publish! do
        association(:study_session).target = session
        revision = lesson_revisions.create!(
          html: doc_html,
          exercises: result.fetch("exercises"),
          reason: "First lesson",
          search_fields: doc_search_fields
        )
        assign_attributes(
          current_revision: revision,
          source_notes: notes,
          source_references: path.source_references,
          reference_html: ref_html,
          language: course_language
        )
      end

      {
        validate_ms: elapsed_ms(validate_started_at, publish_started_at),
        publish_ms: elapsed_ms(publish_started_at, Process.clock_gettime(Process::CLOCK_MONOTONIC)),
        html_bytes: doc_html.bytesize,
        ref_bytes: ref_html.bytesize
      }
    end

    def elapsed_ms(from, to)
      ((to - from) * 1000.0).round(2)
    end

    def log_generation_timings(**fields)
      metrics = fields.compact.map { |key, value| "#{key}=#{value}" }.join(" ")
      Rails.logger.info("Lesson#generate! lesson_id=#{id} #{metrics}")
    end

    def learning_context(target_course = course)
      records = target_course.learning_records.active.order(id: :desc).limit(30)
        .pluck(:kind, :insight).reverse.map { |kind, insight| "#{kind}: #{insight}" }.join("\n")
      [ records, "Teaching preferences: #{target_course.teaching_notes}" ].join("\n")
    end

    def record_revision!(**attributes)
      revision = lesson_revisions.create!(**attributes)
      update!(current_revision: revision)
      revision
    end

    def clear_current_revision
      update_column(:current_revision_id, nil)
    end

    def reindex_current_revision_for_search
      LessonRevision.find_by(id: current_revision_id)&.then { LessonSearch.index(_1) }
    end
end
