require "test_helper"

class Courses::StudyPlanSignaturesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:ada)
    @course = courses(:physics)
    @path = @course.learning_path || @course.create_learning_path!(status: :pending)
    sign_in_as @user
  end

  test "signature is stable while nothing changes" do
    first = signature

    assert_match(/\A\h{64}\z/, first)
    assert_equal first, signature
  end

  test "signature changes when the learning path status changes" do
    first = signature

    @path.update!(status: :generating)

    assert_not_equal first, signature
  end

  test "signature changes when the learning path error_message is set" do
    first = signature

    @path.update!(error_message: "Generation failed")

    assert_not_equal first, signature
  end

  test "signature changes when a session appears for the path" do
    first = signature

    @path.study_sessions.create!(topic: "Forces", position: 0, minutes: 15)

    assert_not_equal first, signature
  end

  test "signature changes when a material appears" do
    first = signature

    create_material(@course)

    assert_not_equal first, signature
  end

  test "signature changes when a material disappears" do
    material = create_material(@course)
    first = signature

    material.destroy!

    assert_not_equal first, signature
  end

  test "signature matches the overview baseline rendered in the view" do
    assert_equal Course::Overview.new(@course.reload, user: @user).study_plan_signature, signature
  end

  test "signature reads the path and counts in one query" do
    assert_queries_match(/FROM (?:learning_paths|study_sessions|materials)/, count: 1) { signature }
  end

  test "signature for a course with no learning path matches the nil-path digest and is stable" do
    course = @user.courses.create!(name: "NoPath")
    course.learning_path&.destroy!
    create_material(course)
    first = signature(course)

    assert_equal first, signature(course)
    assert_equal Course::Overview.study_plan_signature_for(status: nil, updated_at: nil, error_message: nil, sessions_count: 0, materials_count: course.materials.count), first
  end

  test "signature changes when a material appears for a course with no learning path" do
    course = @user.courses.create!(name: "NoPath")
    course.learning_path&.destroy!
    first = signature(course)

    create_material(course)

    assert_not_equal first, signature(course)
  end

  test "the preparing study-plan frame is wired with the signature poll and its rendered signature" do
    course = @user.courses.create!(name: "Biology")
    create_material(course)
    assert_predicate Course::Overview.new(course, user: @user), :plan_preparing?

    get course_path(course)

    assert_response :success
    assert_select "turbo-frame[data-refresh-frame-signature-url-value=?]", course_study_plan_signature_path(course)
    assert_includes response.body, Course::Overview.new(course.reload, user: @user).study_plan_signature
  end

  test "another user's course is a 404" do
    get course_study_plan_signature_path(courses(:compilers)), as: :json

    assert_response :not_found
  end

  test "a missing course is a 404" do
    get course_study_plan_signature_path(999_999), as: :json

    assert_response :not_found
  end

  private
    def signature(course = @course)
      get course_study_plan_signature_path(course), as: :json
      assert_response :success
      JSON.parse(response.body).fetch("signature")
    end
end
