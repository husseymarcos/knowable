require "test_helper"

class MaterialPickerDataTest < ActionView::TestCase
  setup do
    @user = users(:ada)
    @course = courses(:physics)
    Current.session = Session.new(user: @user)
  end

  # The materials panel is display only: it already holds the loaded materials and needs the
  # plan once, so showing capacity must not recount materials or re-ask billing per partial.
  # Enforcement lives in Material::Intake#submit and still reads fresh under its lock.
  test "materials panel reads the plan once and does not recount materials for display capacity" do
    overview = Course::Overview.new(@course, user: @user)
    overview.materials # loaded, as on the course page
    @user.reload # clear memoized subscription checks so the render below is measured fresh
    @course.reload

    sql = []
    counter = lambda do |event|
      sql << event.payload[:sql].to_s if event.payload[:name] != "SCHEMA"
    end
    html = nil
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") do
      html = render(partial: "courses/materials", locals: { course: @course, overview: overview }).to_s
    end

    plan_lookups = sql.select { |query| query.include?(%(FROM "pay_subscriptions")) }
    assert_equal 1, plan_lookups.size, "expected one plan lookup, ran: #{plan_lookups.inspect}"
    material_counts = sql.select { |query| query.match?(/COUNT\(.*FROM "materials"/) }
    assert_empty material_counts, "expected no materials recount, ran: #{material_counts.inspect}"

    rule = Nokogiri::HTML.fragment(html).at_css("[data-course-file-picker-rule-value]")["data-course-file-picker-rule-value"]
    assert_equal @user.plan.remaining_for(:materials, current: @course.materials.count), JSON.parse(rule).fetch("remaining")
  end

  test "picker data without a given remaining still reads intake fresh" do
    data = Material::Intake.picker_data(@course)

    assert_equal Material::Intake.new(@course).remaining_slots, JSON.parse(data[:course_file_picker_rule_value]).fetch("remaining")
  end

  # The remaining picker doors thread the plan and room they already hold into the picker the
  # same way the materials panel does, so display neither recounts materials nor re-asks
  # billing in intake or in either folder-capacity partial. Enforcement is untouched.
  test "onboarding step two reads the plan once and does not recount its loaded materials" do
    onboarding = Course::Onboarding.new(@course, materials: loaded_materials)

    html = nil
    sql = counting_sql { html = render(partial: "onboardings/step_2", locals: { onboarding: onboarding }).to_s }

    assert_equal 1, plan_lookups(sql).size, "expected one plan lookup, ran: #{plan_lookups(sql).inspect}"
    assert_empty material_counts(sql), "expected no materials recount, ran: #{material_counts(sql).inspect}"
    assert_equal @user.plan.remaining_for(:materials, current: onboarding.materials.size), rule_remaining(html)
  end

  test "onboarding upload with a threaded plan and remaining adds no plan lookup or recount" do
    plan = @user.plan
    remaining = plan.remaining_for(:materials, current: @course.materials.count)

    html = nil
    sql = counting_sql { html = render(partial: "onboardings/upload", locals: { course: @course, plan: plan, remaining: remaining }).to_s }

    assert_empty plan_lookups(sql), "expected no plan lookup, ran: #{plan_lookups(sql).inspect}"
    assert_empty material_counts(sql), "expected no materials recount, ran: #{material_counts(sql).inspect}"
    assert_equal remaining, rule_remaining(html)
  end

  test "quiet start with a threaded remaining adds no plan lookup or recount" do
    overview = Course::Overview.new(@course, user: @user)
    overview.materials # loaded by the awaiting_coursework? gate, as on the course page
    remaining = overview.remaining_materials

    html = nil
    sql = counting_sql { html = render(partial: "courses/quiet_start", locals: { course: @course, remaining: remaining }).to_s }

    assert_empty plan_lookups(sql), "expected no plan lookup, ran: #{plan_lookups(sql).inspect}"
    assert_empty material_counts(sql), "expected no materials recount, ran: #{material_counts(sql).inspect}"
    assert_equal remaining, rule_remaining(html)
  end

  test "new course form reads the plan once and does not count an unsaved course's materials" do
    html = nil
    sql = counting_sql { html = render(partial: "courses/form", locals: { course: @user.courses.new }).to_s }

    assert_equal 1, plan_lookups(sql).size, "expected one plan lookup, ran: #{plan_lookups(sql).inspect}"
    assert_empty material_counts(sql), "expected no materials count, ran: #{material_counts(sql).inspect}"
    assert_equal @user.plan.limit_for(:materials), CGI.unescapeHTML(html)[/\"remaining\":(\d+)/, 1].to_i
  end

  private
    def loaded_materials
      @course.materials.with_attached_file.reverse_chronologically.load
    end

    def counting_sql
      sql = []
      counter = ->(event) { sql << event.payload[:sql].to_s if event.payload[:name] != "SCHEMA" }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { yield }
      sql
    end

    def plan_lookups(sql)
      sql.select { |query| query.include?(%(FROM "pay_subscriptions")) }
    end

    def material_counts(sql)
      sql.select { |query| query.match?(/COUNT\(.*FROM "materials"/) }
    end

    def rule_remaining(html)
      rule = Nokogiri::HTML.fragment(html).at_css("[data-course-file-picker-rule-value]")["data-course-file-picker-rule-value"]
      JSON.parse(rule).fetch("remaining")
    end
end
