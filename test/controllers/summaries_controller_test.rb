require "test_helper"

class SummariesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @course = courses(:physics)
    sign_in_as users(:ada)
  end

  test "another user's summary is not found" do
    summary = courses(:compilers).summaries.new(title: "Parsing", status: :ready)
    summary.save!(validate: false)

    get summary_path(summary)

    assert_response :not_found
  end

  test "library index renders cards without selecting summary content cold or warm" do
    store = ActiveSupport::Cache::MemoryStore.new

    Rails.stub(:cache, store) do
      cold_queries = capture_summaries_sql { get summaries_path }
      assert_response :success
      assert_select ".summary-library-card"
      assert_includes response.body, "Motion"
      assert_includes response.body, "A summary."
      content_queries = cold_queries.select { |sql| sql.match?(/SELECT.*"summaries"\."content"/) }
      # Cold preload may batch-load content for cache misses in one query.
      assert_operator content_queries.length, :<=, 1
      content_queries.each { |sql| assert_includes sql, "WHERE" }

      warm_queries = capture_summaries_sql { get summaries_path }
      assert_response :success
      assert_select ".summary-library-card"
      assert_includes response.body, "A summary."
      assert_empty warm_queries.select { |sql| sql.match?(/SELECT.*"summaries"\."content"/) }
    end
  end

  test "course index renders cards without selecting summary content cold or warm" do
    store = ActiveSupport::Cache::MemoryStore.new

    Rails.stub(:cache, store) do
      cold_queries = capture_summaries_sql { get course_summaries_path(@course) }
      assert_response :success
      assert_select ".summary-card"
      assert_includes response.body, "Motion"
      assert_includes response.body, "A summary."
      content_queries = cold_queries.select { |sql| sql.match?(/SELECT.*"summaries"\."content"/) }
      assert_operator content_queries.length, :<=, 1
      content_queries.each { |sql| assert_includes sql, "WHERE" }

      warm_queries = capture_summaries_sql { get course_summaries_path(@course) }
      assert_response :success
      assert_select ".summary-card"
      assert_includes response.body, "A summary."
      assert_empty warm_queries.select { |sql| sql.match?(/SELECT.*"summaries"\."content"/) }
    end
  end

  private
    def capture_summaries_sql
      queries = []
      subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
        queries << payload[:sql] if payload[:sql].match?(/summaries/) && payload[:name] != "SCHEMA" && !payload[:cached]
      end
      yield
      queries
    ensure
      ActiveSupport::Notifications.unsubscribe(subscriber)
    end
end
