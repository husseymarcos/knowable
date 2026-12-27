require "test_helper"

class ApplicationHelperTest < ActionView::TestCase
  setup do
    @user = users(:new_student)
    Current.session = Session.new(user: @user)
  end

  test "design_navigation_courses selects only the nav columns plus hue_index in one query" do
    create_course(name: "Nav One")
    sqls = capture_course_sql { @nav = design_navigation_courses }

    assert_equal 1, sqls.length
    sql = sqls.first
    assert_includes sql, %("courses"."id")
    assert_includes sql, %("courses"."name")
    assert_includes sql, %("courses"."emoji")
    assert_includes sql, %("courses"."color")
    assert_includes sql, "AS hue_index"
    assert_includes sql, "hue_courses.user_id = courses.user_id AND hue_courses.id < courses.id"
    assert_not_includes sql, "teaching_notes"
    assert_not_includes sql, %("courses".*)

    course = @nav.first
    assert course.has_attribute?(:hue_index)
    assert_raises(ActiveModel::MissingAttributeError) { course.teaching_notes }

    # Memoized: a second call issues no further query.
    assert_empty capture_course_sql { design_navigation_courses }
  end

  test "nav hues match the full-list id-order computation when id order differs from created_at order" do
    courses = 10.times.map { |i| create_course(name: "Course #{i}") }
    # Reverse created_at against id order: first-created is most recent.
    courses.each_with_index { |course, i| course.update_columns(created_at: (9 - i).days.ago) }

    old_hues = @user.courses.order(:id).pluck(:id).each_with_index.to_h
    nav = design_navigation_courses

    assert_equal courses.last(8).reverse, nav.to_a
    nav.each do |course|
      assert_equal old_hues.fetch(course.id), course.hue_index
      assert_equal Course::DEFAULT_COLORS[old_hues.fetch(course.id) % Course::DEFAULT_COLORS.length], course_color(course)
    end
    # Id-order proof: nav is created_at-desc (newest-created first), but hues
    # still follow id order, so the first nav course gets hue 9 (emerald),
    # not the hue 0 that nav-order semantics would have given it.
    assert_equal 9, nav.first.hue_index
    assert_equal "emerald", course_color(nav.first)
    assert_equal "violet", course_color(nav.second)
  end

  test "all-uncolored nav colors need only the nav query, with no hue pluck" do
    3.times { |i| create_course(name: "Plain #{i}") }
    sqls = capture_course_sql do
      design_navigation_courses.each { |course| course_color(course) }
    end

    assert_equal 1, sqls.count { |sql| sql.match?(/FROM "courses"/) }
    assert_empty sqls.select { |sql| sql.match?(/ORDER BY "courses"\."id" ASC LIMIT/) }
  end

  test "colored nav courses short-circuit without any hue query" do
    create_course(name: "Rose", color: "rose")
    create_course(name: "Teal", color: "teal")
    nav = design_navigation_courses

    sqls = capture_course_sql do
      assert_equal "rose", course_color(nav.find { |c| c.name == "Rose" })
      assert_equal "teal", course_color(nav.find { |c| c.name == "Teal" })
    end
    assert_empty sqls
  end

  test "full-record caller falls back to the hue pluck and does not default to hue 0" do
    create_course(name: "First")
    second = create_course(name: "Second")
    full = Course.find(second.id)
    assert_not full.has_attribute?(:hue_index)

    sqls = capture_course_sql { @color = course_color(full) }

    assert_equal "emerald", @color
    assert sqls.any? { |sql| sql.match?(/SELECT "courses"\."id".*ORDER BY "courses"\."id" ASC/) }
  end

  private
  test "exams partial renders edit forms from overview exams without re-querying" do
    course = courses(:physics)
    course.exams.create!(title: "Physics final", date: Date.new(2026, 10, 15))
    overview = Course::Overview.new(course, user: course.user)
    overview.exams
    @course = course

    html = nil
    assert_queries_match(/FROM "exams"/, count: 0) do
      html = render(partial: "learning_paths/exams", locals: { overview: overview }).to_s
    end

    assert_includes html, "Physics final"
    assert_includes html, "Update exam"
  end

    def create_course(name:, color: nil)
      Course.create!(user: @user, name: name, color: color)
    end

    def capture_course_sql
      sqls = []
      subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
        sqls << payload[:sql] if payload[:name] != "SCHEMA" && payload[:sql].match?(/FROM "courses"|SELECT .*hue_courses/)
      end
      yield
      sqls
    ensure
      ActiveSupport::Notifications.unsubscribe(subscriber)
    end
end
