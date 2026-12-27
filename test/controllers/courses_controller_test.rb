require "test_helper"

class CoursesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:ada)
    @course = courses(:physics)
    sign_in_as @user
  end

  test "cannot delete another user's course" do
    assert_no_difference "Course.count" do
      delete course_path(courses(:compilers))
    end
    assert_response :not_found
  end

  # The rule behind these two lives in Material::Intake and is tested there. What only a
  # controller can prove is that a refused course is rolled back and that the student is sent
  # back to the form with the reason on it.
  test "course creation refuses a batch beyond the file limit and rolls the course back" do
    user = users(:new_student)
    sign_in_as user

    assert_no_difference -> { Course.count } do
      post courses_path, params: { course: { name: "Algorithms", emoji: "🔬" }, files: Array.new(material_limit + 1) { fixture_file_upload("notes.txt", "text/plain") } }
    end

    assert_redirected_to new_course_path
    assert_equal "Choose up to #{material_limit} files per course.", flash[:alert]
  end

  test "quiet start threads the overview's remaining room into the picker rule" do
    user = users(:new_student)
    sign_in_as user
    course = user.courses.create!(name: "Quiet Physics")

    get course_path(course)

    assert_response :success
    assert_select ".course-start"
    assert_equal user.plan.limit_for(:materials), CGI.unescapeHTML(response.body)[/"remaining":(\d+)/, 1].to_i
  end

  test "lists only the signed-in user's courses" do
    get courses_path

    assert_response :success
    assert_select "body[data-design='app']"
    assert_select "#courses-view .course-tile h2", text: @course.name
    assert_select "img.desk-nova[src*='nova/reading']", count: 1
    assert_select "#courses-view .course-tile h2", text: courses(:compilers).name, count: 0
    assert_select "#courses-view a.course-tile[href=?][aria-label=?]", course_path(@course), "Open #{@course.name}"
    assert_select "link[rel='stylesheet'][href^='/assets/shell-']"
    assert_select ".app-layout", count: 0
    assert_select ".topbar #more, .topbar #options", count: 0
  end

  test "one user cannot open another user's course" do
    get course_path(courses(:compilers))

    assert_response :not_found
  end

  test "a study-plan frame request renders only the path partial" do
    get course_path(@course), headers: { "Turbo-Frame" => "study_plan_course_#{@course.id}" }

    assert_response :success
    assert_select "turbo-frame#study_plan_course_#{@course.id}"
    assert_select ".path-empty h2", text: "Preparing your lessons."
    assert_select ".course-tabs", count: 0
    assert_select ".content.course-home", count: 0
  end

  test "a full course request still renders the whole page including the study-plan frame" do
    get course_path(@course)

    assert_response :success
    assert_select ".course-tabs"
    assert_select "turbo-frame#study_plan_course_#{@course.id}"
    assert_select ".path-empty h2", text: "Preparing your lessons."
  end

  test "adding a second course explains Pro and refuses creation" do
    get new_course_path

    assert_response :success
    assert_select ".second-course h1", text: "Add a second course with Pro"
    assert_select ".second-course-head", text: /Physics/
    assert_select ".second-course-plan:not(.is-pro) .second-course-badge", text: "Your plan"
    assert_select ".second-course-plan.is-pro .second-course-price", text: /8.*USD \/ month/
    assert_select ".second-course-plan.is-pro form[action=?][method=post]", billing_checkout_path(interval: "month")
    assert_select "a.second-course-stay[href=?]", course_path(@course)
    assert_select "form.course-setup-form", count: 0

    assert_no_difference "Course.count" do
      post courses_path, params: { course: { name: "Second course" } }
    end
    assert_redirected_to new_course_path
  end

  private
    def create_period(attributes = {})
      @user.exam_periods.create!({
        starts_on: Date.new(2026, 10, 5), ends_on: Date.new(2026, 10, 16),
        break_ends_on: Date.new(2026, 10, 23), daily_minutes: 120, paused_course_ids: []
      }.merge(attributes))
    end

    def with_annual_variant(value)
      base = Rails.application.credentials.lemon_squeezy
      overridden = ActiveSupport::OrderedOptions.new.update(base.to_h.merge(annual_variant_id: value))
      Rails.application.credentials.stub(:lemon_squeezy, -> { overridden }) { yield }
    end

    def material_limit(tier = :free)
      Plan.new(tier:).limit_for(:materials)
    end
end
