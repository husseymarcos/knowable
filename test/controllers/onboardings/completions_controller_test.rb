require "test_helper"

class Onboardings::CompletionsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:new_student)
    sign_in_as @user
    post onboarding_path, params: { course: { name: "Physics II" } }
    @course = @user.courses.find_by!(name: "Physics II")
  end

  test "course without processing material completes onboarding" do
    post onboarding_completion_path

    assert_redirected_to home_path
    get onboarding_path
    assert_redirected_to home_path
  end

  test "processing material blocks completion" do
    create_material(@course, status: :processing)

    post onboarding_completion_path

    assert_redirected_to onboarding_path
    assert_equal "Your materials are still being prepared.", flash[:alert]
  end
  test "ready coursework starts the study path directly" do
    material = create_material(@course, status: :ready)
    path = @course.reload.learning_path
    get onboarding_path(step: 3)
    assert_select "input[name='user[study_minutes]']"
    assert_select "input[type='checkbox'][name='user[study_days][]']", count: 7
    assert_enqueued_with(job: GenerateJob, args: [path]) do
      post onboarding_completion_path, params: { user: { study_minutes: 45, study_days: ["", "2", "4"], study_timezone: "America/Argentina/Buenos_Aires" } }
    end
    assert_redirected_to course_path(@course)
    assert_equal 45, @user.reload.study_minutes
    assert_equal [2, 4], @user.study_days
    assert_equal "America/Argentina/Buenos_Aires", @user.study_timezone
    assert_equal [material.id], path.reload.material_ids
  end

  test "invalid availability keeps onboarding open without building a path" do
    create_material(@course, status: :ready)
    post onboarding_completion_path, params: { user: { study_minutes: 45, study_days: [""], study_timezone: "UTC" } }
    assert_redirected_to onboarding_path(step: 3)
    assert @course.reload.learning_path.pending?
    assert_empty @course.learning_path.study_sessions
    assert_equal [1, 2, 3, 4, 5], @user.reload.study_days
    get onboarding_path(step: 3)
    assert_response :success
  end
end
