require "test_helper"

class OnboardingsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:new_student)
    sign_in_as @user
  end

  # A file that fails to prepare used to end the flow: Continue stayed disabled, completion
  # bounced straight back here, and the tile offered no way forward. The student has to be able
  # to retry the file or drop it, and either one has to lead somewhere.

  # A file that fails preparation is terminal, so it must not hold the student on step two or
  # bounce them back from completion. The rest of their coursework still gets them studying.
  test "a failed file does not block finishing, and says what to do about it" do
    course = start_course
    failed = create_material(course, status: :error)
    failed.fail!(RuntimeError.new("boom"))
    create_material(course, filename: "good.pdf", status: :ready)

    post onboarding_completion_path, params: { user: { study_minutes: 30, study_days: [1, 2, 3, 4, 5] } }

    assert_redirected_to course_path(course)
    assert_equal "1 file could not be prepared. Retry it from your course.", flash[:notice]
  end

  test "ready coursework lets onboarding finish while other files prepare" do
    course = start_course
    create_material(course, status: :ready)
    processing = create_material(course, filename: "later.txt", status: :processing)

    get onboarding_path
    assert_select "form[action=?] button", onboarding_completion_path, text: "Prepare my first lesson"
    assert_select ".first-lesson-note", count: 0

    assert_no_changes -> { @user.reload.study_days } do
      post onboarding_completion_path
    end
    assert_redirected_to course_path(course)
    assert processing.reload.processing?
    assert_equal 1, @user.courses.count
  end

  test "first lesson opens directly when a course already has a prepared path" do
    course = start_course
    create_material(course, status: :ready)
    path = course.learning_path
    path.update!(status: :ready, material_ids: course.materials.ids)
    study_session = path.study_sessions.create!(topic: "Choose an object", position: 0, minutes: 15)

    post onboarding_completion_path

    assert_redirected_to lesson_path(study_session.reload.lesson)
    assert_nil study_session.completed_at
  end

  private
    def start_course
      post onboarding_path, params: { course: { name: "Physics II", description: "Mechanics" } }
      @user.courses.find_by!(name: "Physics II")
    end
end
