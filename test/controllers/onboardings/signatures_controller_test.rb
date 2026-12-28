require "test_helper"

class Onboardings::SignaturesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:new_student)
    sign_in_as @user
  end

  test "signature is stable while nothing changes" do
    course = start_course
    create_material(course, status: :processing)

    first = signature
    assert_match(/\A\h{64}\z/, first)
    assert_equal first, signature
  end

  test "signature covers a course with no materials yet" do
    course = start_course

    assert_equal Course::Onboarding.new(course, materials: []).materials_signature, signature
    assert_match(/\A\h{64}\z/, signature)
    assert_equal signature, signature
  end

  test "signature matches the baseline fed from the materials pluck" do
    course = start_course
    create_material(course, status: :processing)
    create_material(course, status: :ready)

    expected = Course::Onboarding.new(course, materials: course.materials.order(:id).to_a).materials_signature
    assert_equal expected, signature
  end

  test "signature changes when a file finishes preparing" do
    course = start_course
    material = create_material(course, status: :processing)
    first = signature

    material.update!(status: :ready)

    assert_not_equal first, signature
  end

  test "signature changes when a material's updated_at is touched" do
    course = start_course
    material = create_material(course, status: :processing)
    first = signature

    travel 1.second do
      material.touch
      assert_not_equal first, signature
    end
  end

  test "signature changes when a file crosses the stale threshold, with no writes" do
    course = start_course

    freeze_time do
      material = create_material(course, status: :processing)
      material.update_column(:updated_at, (Generatable::STALE_AFTER - 30.seconds).ago)
      first = signature

      travel 31.seconds
      assert_not_equal first, signature
    end
  end

  test "signature reads the course and its materials in one query" do
    course = start_course
    create_material(course, status: :processing)

    assert_queries_match(/FROM "courses"|FROM "materials"/, count: 1) do
      signature
    end
  end

  test "the preparing panel is wired with the signature poll and its rendered signature" do
    course = start_course
    create_material(course, status: :processing)

    get onboarding_path

    assert_response :success
    assert_select "turbo-frame[data-refresh-frame-signature-url-value=?]", onboarding_signature_path
    expected = Course::Onboarding.new(course, materials: course.materials.order(:id).to_a).materials_signature
    assert_includes response.body, expected
  end

  test "no onboarding course in session is a 404" do
    get onboarding_signature_path, as: :json

    assert_response :not_found
  end

  test "another user's onboarding course is a 404" do
    course = start_course
    create_material(course, status: :processing)
    assert_equal signature, signature

    sign_in_as users(:ada)
    get onboarding_signature_path, as: :json

    assert_response :not_found
  end

  private
    def start_course
      post onboarding_path, params: { course: { name: "Physics II", description: "Mechanics" } }
      @user.courses.find_by!(name: "Physics II")
    end

    def signature
      get onboarding_signature_path, as: :json
      assert_response :success
      JSON.parse(response.body).fetch("signature")
    end
end
