require "test_helper"

class Lesson::RecallTest < ActiveSupport::TestCase
  JARGON = '<aside class="lesson-callout lesson-callout--jargon"><p><strong>%s:</strong> %s</p></aside>'

  class CountingCache < SimpleDelegator
    attr_reader :fetch_count, :read_multi_count, :write_multi_count, :read_multi_key_counts

    def initialize(store)
      super
      reset_counts!
    end

    def reset_counts!
      @fetch_count = 0
      @read_multi_count = 0
      @write_multi_count = 0
      @read_multi_key_counts = []
    end

    def fetch(*args, **kwargs, &block)
      @fetch_count += 1
      __getobj__.fetch(*args, **kwargs, &block)
    end

    def read_multi(*keys, **options)
      @read_multi_count += 1
      @read_multi_key_counts << keys.size
      __getobj__.read_multi(*keys, **options)
    end

    def write_multi(entries, **options)
      @write_multi_count += 1
      __getobj__.write_multi(entries, **options)
    end
  end

  test "ideas are the terms a lesson defines in plain words, with the part that explains each" do
    document = Lesson::HtmlDocument.new(article(
      "<section><h2>One</h2><p><strong>Bold</strong> text is no definition.</p></section>",
      "<section><h2>Two</h2>#{format(JARGON, "Net force", "all the pushes added up.")}<aside class=\"lesson-callout lesson-callout--jargon\"><p>No term here.</p></aside></section>"
    ))

    assert_equal [ [ "Net force", "All the pushes added up.", 1 ] ], document.ideas.map { |idea| [ idea.term, idea.meaning, idea.section ] }
  end

  test "Nova recalls this lesson's terms and those of finished lessons in the same course" do
    finished = lesson_with("Net force", completed_at: Time.current)
    lesson_with("Unread term")
    lesson_with("Other course", course: users(:ada).courses.create!(name: "History"), completed_at: Time.current)
    current = lesson_with("Torque")

    assert_equal [ [ "Torque", current.id ], [ "Net force", finished.id ] ], current.recall_ideas.map { |idea| idea.values_at(:term, :lesson_id) }
    assert_equal "One", current.recall_ideas.first[:source]
  end

  test "recall_ideas does not load the learning path when the study session is loaded" do
    current = lesson_with("Torque")
    current.study_session

    sqls = []
    callback = ->(_name, _start, _finish, _id, payload) { sqls << payload[:sql].to_s if payload[:sql].to_s.include?("learning_paths") }
    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { current.recall_ideas }

    assert_empty sqls, "recall_ideas must use learning_path_id from the loaded session, not load the path: #{sqls.inspect}"
  end

  test "a cached recall for an earlier lesson loads no revision HTML on the second call" do
    finished = lesson_with("Net force", completed_at: Time.current)
    current = lesson_with("Torque")

    Rails.stub(:cache, ActiveSupport::Cache::MemoryStore.new) do
      first_revision_sql = capture_revision_sql { current.recall_ideas }
      assert first_revision_sql.any? { |sql| sql.include?(%(SELECT "lesson_revisions"."id", "lesson_revisions"."html")) }, "first call should load full earlier revisions: #{first_revision_sql.inspect}"

      second_revision_sql = capture_revision_sql { current.recall_ideas }
      assert second_revision_sql.any?, "expected the minimal revision rows to still be queried"
      assert second_revision_sql.all? { |sql| sql.include?(%(SELECT "lesson_revisions"."id", "lesson_revisions"."updated_at")) }, "cache hit must load only minimal revision rows: #{second_revision_sql.inspect}"
      assert_equal [ [ "Torque", current.id ], [ "Net force", finished.id ] ], current.recall_ideas.map { |idea| idea.values_at(:term, :lesson_id) }
    end
  end

  test "a warm recall reads every earlier revision in one read_multi and never per-key fetch" do
    finished_lessons = %w[Alpha Beta Gamma].map { |term| lesson_with(term, completed_at: Time.current) }
    current = lesson_with("Torque")
    cache = CountingCache.new(ActiveSupport::Cache::MemoryStore.new)

    Rails.stub(:cache, cache) do
      current.recall_ideas
      assert_equal 0, cache.fetch_count
      assert_equal 1, cache.read_multi_count
      assert_equal 1, cache.write_multi_count
      assert_equal [ 3 ], cache.read_multi_key_counts

      cache.reset_counts!
      result = current.recall_ideas

      assert_equal 0, cache.fetch_count
      assert_equal 1, cache.read_multi_count
      assert_equal [ 3 ], cache.read_multi_key_counts
      assert_equal 0, cache.write_multi_count
      assert_equal %w[Alpha Beta Gamma Torque], result.map { |idea| idea[:term] }.sort
      assert_equal finished_lessons.map(&:id).sort, result.reject { |idea| idea[:lesson_id] == current.id }.map { |idea| idea[:lesson_id] }.sort
    end
  end

  test "a cached empty recall loads no revision HTML on the second call" do
    lesson_with("Net force", completed_at: Time.current)
    create_ready_lesson(topic: "No terms", html: article("<section><h2>One</h2><p>Plain prose.</p></section>"))
      .tap { |lesson| lesson.study_session.update!(completed_at: Time.current) }
    current = lesson_with("Torque")

    Rails.stub(:cache, ActiveSupport::Cache::MemoryStore.new) do
      current.recall_ideas

      second_revision_sql = capture_revision_sql { current.recall_ideas }
      assert second_revision_sql.all? { |sql| sql.include?(%(SELECT "lesson_revisions"."id", "lesson_revisions"."updated_at")) }, "cached [] must not reload HTML: #{second_revision_sql.inspect}"
      assert_equal [ "Net force", "Torque" ], current.recall_ideas.map { |idea| idea[:term] }.sort
    end
  end

  test "renaming an earlier lesson updates the title-fallback source even on a cache hit" do
    finished = create_ready_lesson(topic: "Original title", html: article("<section>#{format(JARGON, "Orphan term", "no heading here.")}</section>"))
    finished.study_session.update!(completed_at: Time.current)
    current = lesson_with("Torque")

    Rails.stub(:cache, ActiveSupport::Cache::MemoryStore.new) do
      assert_equal "Original title", current.reload.recall_ideas.find { |idea| idea[:term] == "Orphan term" }[:source]

      finished.update!(title: "Renamed title")

      assert_equal "Renamed title", current.reload.recall_ideas.find { |idea| idea[:term] == "Orphan term" }[:source]
    end
  end

  test "repointing an earlier lesson to a new revision yields the new revision's terms" do
    finished = lesson_with("Alpha", completed_at: Time.current)
    current = lesson_with("Torque")

    Rails.stub(:cache, ActiveSupport::Cache::MemoryStore.new) do
      assert_equal %w[Torque Alpha], current.reload.recall_ideas.map { |idea| idea[:term] }

      new_revision = finished.lesson_revisions.create!(html: article("<section><h2>Two</h2>#{format(JARGON, "Beta", "a new term.")}</section>"))
      finished.update!(current_revision: new_revision)

      assert_equal %w[Torque Beta], current.reload.recall_ideas.map { |idea| idea[:term] }
    end
  end

  test "a problem belongs to the part it names, or to the set at the end" do
    sections = [ 1, "2", nil, 0, "x" ].map { |part| task({ "question" => "?", "answer" => "!", "part" => part }.compact).section }
    assert_equal [ 0, 1, nil, nil, nil ], sections
  end

  test "two misses in a row mean stuck; a correct answer clears it" do
    miss, hit = [ "needs_practice", "correct" ].map { |outcome| Attempt.new(status: "ready", outcome: outcome) }
    exercise = { "question" => "?", "answer" => "!" }

    assert_not task(exercise, [ miss ]).stuck?
    assert task(exercise, [ hit, miss, miss ]).stuck?
    assert_not task(exercise, [ miss, miss, hit ]).stuck?
  end

  private
    def capture_revision_sql
      sqls = []
      callback = ->(_name, _start, _finish, _id, payload) { sqls << payload[:sql].to_s if payload[:sql].to_s.include?("lesson_revisions") }
      ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { yield }
      sqls
    end

    def article(*sections) = "<article><h1>Lesson</h1>#{sections.join}</article>"

    def lesson_with(term, course: courses(:physics), completed_at: nil)
      create_ready_lesson(course, topic: "About #{term}", html: article("<section><h2>One</h2>#{format(JARGON, term, "what it means.")}</section>"))
        .tap { |lesson| lesson.study_session.update!(completed_at: completed_at) if completed_at }
    end

    def task(exercise, attempts = [])
      Lesson::Practice::Task.new(index: 0, exercise: exercise, attempts: attempts, revealed: false, active: false)
    end
end
