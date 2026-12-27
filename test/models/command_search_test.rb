require "test_helper"

class CommandSearchTest < ActiveSupport::TestCase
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

  setup do
    @user = users(:ada)
  end

  test "ranks exact topic ahead of title prefix, title typo, and body match" do
    body_match = create_ready_lesson(
      topic: "Motion",
      html: "<article><h1>Motion</h1><section><h2>Notes</h2><p>Friction resists sliding.</p></section></article>"
    ).tap { |lesson| lesson.update!(title: "Motion overview") }
    typo_title = create_ready_lesson(
      topic: "Surfaces",
      html: "<article><h1>Fricton</h1><section><h2>Notes</h2><p>Surface contact.</p></section></article>"
    ).tap { |lesson| lesson.update!(title: "Fricton in practice") }
    exact_topic = create_ready_lesson(
      topic: "Friction",
      html: "<article><h1>Sliding</h1><section><h2>Notes</h2><p>Contact forces.</p></section></article>"
    ).tap { |lesson| lesson.update!(title: "Sliding forces") }
    prefix_title = create_ready_lesson(
      topic: "Contact",
      html: "<article><h1>Frictional</h1><section><h2>Notes</h2><p>Opposes motion.</p></section></article>"
    ).tap { |lesson| lesson.update!(title: "Frictional resistance") }

    matches = CommandSearch.new(@user, "friction").lessons

    assert_equal [ exact_topic, prefix_title, typo_title, body_match ], matches.map(&:lesson)
  end

  test "requires all query words across fields and links to the best matching section" do
    partial = create_ready_lesson(
      topic: "Forces only",
      html: "<article><h1>Forces</h1><section><h2>Intro</h2><p>Pushes and pulls.</p></section></article>"
    )
    full = create_ready_lesson(
      topic: "Forces",
      html: "<article><h1>Forces</h1><section><h2>Intro</h2><p>General mechanics.</p></section><section><h2>Attraction</h2><p>Gravity pulls masses together.</p></section></article>"
    )

    matches = CommandSearch.new(@user, "forces gravity").lessons

    assert_equal [ full ], matches.map(&:lesson)
    assert_not_includes matches.map(&:lesson), partial
    assert_equal "lesson-section-1", matches.sole.anchor
    assert_includes matches.sole.excerpt, "Gravity pulls masses together."
  end

  test "typo matching accepts one insertion removal or substitution at any position" do
    search = CommandSearch.new(@user, "friction")

    %w[xfriction fricction frictionx riction fricton frictio xriction fricxion frictiox].each do |word|
      assert search.matches?(word), "Expected friction to match #{word}"
    end
  end

  test "typo matching rejects multiple edits and transposed characters" do
    search = CommandSearch.new(@user, "friction")

    %w[frcton fricxxon friciton xf rictio].each do |word|
      assert_not search.matches?(word), "Expected friction not to match #{word}"
    end
  end

  test "short query words require an exact match or prefix" do
    search = CommandSearch.new(@user, "wave")

    assert search.matches?("wave")
    assert search.matches?("waves")
    assert_not search.matches?("wove")
    assert_not search.matches?("wav")
  end

  test "accented text is normalized before matching typos and builds a centered excerpt" do
    search = CommandSearch.new(@user, "regulación")

    assert search.matches?("regulácion")
    assert search.matches?("regulacíonx")
    assert search.matches?("regulácin")
    assert_not search.matches?("reglacin")

    lesson = create_ready_lesson(
      topic: "Derecho",
      html: "<article><h1>Normas</h1><section><p>One two three four five six seven eight REGULACIÓN nine ten.</p></section></article>"
    )
    expected = "… four five six seven eight REGULACIÓN nine ten."

    Rails.stub(:cache, ActiveSupport::Cache::MemoryStore.new) do
      first = CommandSearch.new(@user, "regulación").lessons.sole
      assert_equal lesson, first.lesson
      assert_equal expected, first.excerpt

      # Cached document terms let subsequent searches build excerpts without re-normalizing the body.
      second = CommandSearch.new(@user, "regulación").lessons.sole
      assert_equal expected, second.excerpt
    end
  end

  test "blank query shows the four newest courses without loading every course" do
    6.times { |index| @user.courses.create!(name: "Extra #{index}") }

    assert_equal 4, CommandSearch.new(@user, "").courses.size
    assert_equal 4, CommandSearch.new(@user, "   ").courses.size
  end

  test "blank query recent lessons skip revision HTML they never render" do
    lesson = create_ready_lesson(topic: "Motion", html: "<article><h1>Motion</h1></article>")
    expected_name = lesson.course.name
    expected_minutes = lesson.study_session.minutes

    match = CommandSearch.new(@user, "").lessons.find { |candidate| candidate.lesson == lesson }

    assert match
    assert_nil match.excerpt
    assert_not match.lesson.association(:current_revision).loaded?
    assert_no_queries do
      assert_equal expected_name, match.lesson.course.name
      assert_equal expected_minutes, match.lesson.study_session.minutes
    end
  end

  test "second search reads candidate documents in one read_multi with no fetch or writes" do
    lessons = 2.times.map do |index|
      create_ready_lesson(
        topic: "Friction #{index}",
        html: "<article><h1>Friction</h1><section><h2>Notes</h2><p>Friction resists sliding.</p></section></article>"
      ).tap { |lesson| lesson.update!(title: "Friction notes #{index}") }
    end
    cache = CountingCache.new(ActiveSupport::Cache::MemoryStore.new)

    Rails.stub(:cache, cache) do
      assert_equal lessons.map(&:id).sort, CommandSearch.new(@user, "friction").lessons.map { |match| match.lesson.id }.sort
      assert_equal 0, cache.fetch_count
      assert_equal 1, cache.read_multi_count
      assert_equal 1, cache.write_multi_count

      cache.reset_counts!
      assert_equal lessons.map(&:id).sort, CommandSearch.new(@user, "friction").lessons.map { |match| match.lesson.id }.sort
      assert_equal 0, cache.fetch_count
      assert_equal 1, cache.read_multi_count
      assert_equal [ lessons.size ], cache.read_multi_key_counts
      assert_equal 0, cache.write_multi_count
    end
  end

  test "blank and non-blank courses expose only id name and emoji" do
    [ "", "Physics" ].each do |query|
      courses = CommandSearch.new(@user, query).courses
      assert courses.any?, "Expected courses for #{query.inspect}"
      courses.each do |course|
        assert_equal %w[emoji id name], course.attributes.keys.sort
        assert course.id
        assert course.name.present?
        assert course.emoji.present?
      end
    end
  end
end
