require "test_helper"

class MaterialIntakeHelperTest < ActionView::TestCase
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
    assert_equal @user.plan.limit_for(:materials) - @course.materials.count, JSON.parse(rule).fetch("remaining")
  end

  test "picker data without a given remaining still reads intake fresh" do
    data = material_intake_picker_data(@course)

    assert_equal Material::Intake.for(@course).remaining_slots, JSON.parse(data[:course_file_picker_rule_value]).fetch("remaining")
  end
end
