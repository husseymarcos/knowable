require "test_helper"

class SearchesControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as users(:ada)
    @course = courses(:physics)
    path = @course.create_learning_path!(status: :ready)
    session = path.study_sessions.create!(topic: "Identify forces", position: 0, minutes: 15)
    @lesson = session.create_lesson!(status: :ready, title: "Draw a force diagram", source_notes: "secretkeyword")
    @revision = @lesson.lesson_revisions.create!(html: "<article><h1>Forces</h1><section><h2>Choose an object</h2><p>Start with a book.</p></section><section><h2>Interactions</h2><p>Gravity and friction act on the object. Aceleración measures a change in velocity.</p></section></article>", exercises: [])
    @lesson.update!(current_revision: @revision)
  end

  test "cached search content follows current revisions and edits" do
    Rails.stub(:cache, ActiveSupport::Cache::MemoryStore.new) do
      get search_path(q: "friction")
      assert_select ".command-lesson", count: 1
      travel 1.second do
        @revision.update!(html: "<article><h1>Momentum</h1><section><h2>Impulse</h2><p>Momentum changes.</p></section></article>")
        get search_path(q: "friction")
        assert_select ".command-lesson", count: 0
        get search_path(q: "impulse")
        assert_select ".command-lesson", count: 1
      end
      @lesson.update!(current_revision: @lesson.lesson_revisions.create!(html: "<article><h1>Energy</h1></article>", exercises: []))
      get search_path(q: "impulse")
      assert_select ".command-lesson", count: 0
    end
  end

  test "keywords find a lesson and open the matching section" do
    get search_path(q: "friction")
    assert_response :success
    assert_select ".command-lesson[href=?]", lesson_path(@lesson, anchor: "lesson-section-1") do
      assert_select "strong", @lesson.title
      assert_select ".command-excerpt", text: /Gravity and friction/
      assert_select ".command-context", text: /Physics.*15 min/
    end
    assert_equal "no-store", response.headers["Cache-Control"]
  end

  test "cached lessons match topics accents prefixes and small typos across queries" do
    Rails.stub(:cache, ActiveSupport::Cache::MemoryStore.new) do
      2.times do
        ["identify forces", "ACELERACION", "frict", "fricton", "frictiom", "fricttion", "what is friction"].each do |query|
          get search_path(q: query)
          assert_select ".command-lesson strong", @lesson.title, "Expected match for #{query}"
        end
        get search_path(q: "friction photosynthesis")
        assert_select ".command-lesson", count: 0
      end
    end
  end

  test "an exact section match outranks a prefix even when the prefix appears first" do
    @revision.update!(html: "<article><section><p>Frictional forces.</p></section><section><p>Frictional forces include friction.</p></section></article>")

    Rails.stub(:cache, ActiveSupport::Cache::MemoryStore.new) do
      2.times do
        get search_path(q: "friction")
        assert_select ".command-lesson[href=?]", lesson_path(@lesson, anchor: "lesson-section-1")
      end
    end
  end

  test "title matches rank before content matches and every query term must match" do
    session = @lesson.study_session.learning_path.study_sessions.create!(topic: "Friction", position: 1, minutes: 15)
    titled = session.create_lesson!(status: :ready, title: "Friction")
    titled.update!(current_revision: titled.lesson_revisions.create!(html: @revision.html, exercises: []))
    get search_path(q: "friction")
    assert_select ".command-lesson strong" do |titles|
      assert_equal ["Friction", @lesson.title], titles.map(&:text)
    end
    get search_path(q: "friction photosynthesis")
    assert_select ".command-lesson", count: 0
    assert_select ".command-empty", text: /No matches/
  end

  test "search excludes other users pending lessons private notes and old revisions" do
    outsider = users(:new_student).courses.create!(name: "Private astronomy")
    path = outsider.learning_path || outsider.create_learning_path!
    path.update!(status: :ready)
    session = path.study_sessions.create!(topic: "Private gravity", position: 0, minutes: 15)
    other = session.create_lesson!(status: :ready, title: "Private friction")
    other.update!(current_revision: other.lesson_revisions.create!(html: @revision.html, exercises: []))
    @lesson.lesson_revisions.create!(html: "<article><h1>obsoletekeyword</h1></article>", exercises: [])
    ["secretkeyword", "obsoletekeyword", "Private"].each do |query|
      get search_path(q: query)
      assert_select ".command-result", count: 0
    end
    get search_path(q: "friction")
    assert_select ".command-lesson", count: 1
    @lesson.update!(status: :generating)
    get search_path(q: "friction")
    assert_select ".command-lesson", count: 0
  end

  test "multiword matches combine metadata and content while keeping the best section" do
    Rails.stub(:cache, ActiveSupport::Cache::MemoryStore.new) do
      get search_path(q: "physics fricton")

      assert_select ".command-lesson[href=?]", lesson_path(@lesson, anchor: "lesson-section-1") do
        assert_select ".command-excerpt", text: /Gravity and friction/
      end
      get search_path(q: "physics photosynthesis")
      assert_select ".command-lesson", count: 0
    end
  end

  test "metadata-only matches open the lesson without a section anchor" do
    get search_path(q: "identify")

    assert_select ".command-lesson[href=?]", lesson_path(@lesson) do
      assert_select "strong", @lesson.title
      assert_select ".command-excerpt", text: /Forces/
    end
  end

  test "the result limit keeps the highest ranked lessons with their section links" do
    9.times do |index|
      session = @lesson.study_session.learning_path.study_sessions.create!(topic: "Example #{index}", position: index + 1, minutes: 15)
      lesson = session.create_lesson!(status: :ready, title: "Example #{index}")
      lesson.update!(current_revision: lesson.lesson_revisions.create!(html: @revision.html, exercises: []))
    end
    @lesson.update!(title: "Friction", updated_at: 1.day.ago)

    get search_path(q: "friction")

    assert_select ".command-lesson", count: 8
    assert_select ".command-lesson" do |links|
      assert_equal lesson_path(@lesson, anchor: "lesson-section-1"), links.first["href"]
      assert_equal "Friction", links.first.at_css("strong").text
    end
  end

  test "search includes courses beyond the sidebar and offers recent lessons without a query" do
    6.times { |index| users(:ada).courses.create!(name: "Extra course #{index}") }
    get search_path(q: "physics")
    assert_select "a[href=?]", course_path(@course)
    get search_path
    assert_select ".command-group", text: /Recent lessons/
    assert_select ".command-lesson strong", @lesson.title
    assert_select ".command-page", count: 4
  end

  test "search requires authentication" do
    delete session_path
    get search_path(q: "friction")
    assert_redirected_to login_path(return_to: search_path(q: "friction"))
  end
end
