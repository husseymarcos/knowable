require "test_helper"

class OnboardingsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:new_student)
    sign_in_as @user
  end

  test "new user creates a course shell" do
    assert_difference -> { @user.courses.count } do
      post onboarding_path, params: { course: { name: "Physics II", description: "Mechanics", emoji: "⚛️" } }
    end

    assert_redirected_to onboarding_path
    assert_equal "⚛️", @user.courses.sole.emoji
  end

  test "onboarding collects class days instead of description and validates them" do
    get onboarding_path
    assert_select "select[name='course[emoji]']", count: 0
    assert_select "textarea[name='course[description]']", count: 0
    assert_select "input[type='checkbox'][name='course[class_days][]']", count: 7
    post onboarding_path, params: { course: { name: "Physics II", class_days: ["", "2", "4"] } }
    assert_equal [2, 4], @user.courses.find_by!(name: "Physics II").class_days
    patch onboarding_path, params: { course: { name: "Physics II", class_days: ["99"] } }
    assert_response :unprocessable_content
    assert_equal [2, 4], @user.courses.find_by!(name: "Physics II").class_days
  end

  test "updates the course shell" do
    course = start_course

    patch onboarding_path, params: { course: { name: "Physics III", emoji: "🚀" } }

    assert_redirected_to onboarding_path
    assert_equal "Physics III", course.reload.name
    assert_equal "🚀", course.emoji
  end

  test "folder review explains plan capacity and opens pricing in another tab" do
    start_course
    get onboarding_path

    assert_select '[data-course-file-picker-target="reviewCapacity"][hidden]' do
      assert_select "p", text: /Your Free plan includes 10 files per course. Pro includes 25 files per course./
      assert_select "a[href='#{pricing_path}'][target='_blank'][rel='noopener noreferrer']", text: /View upgrade options/
    end

    customer = Pay::Customer.create!(owner: @user, processor: :lemon_squeezy, default: true)
    Pay::Subscription.create!(customer: customer, processor_id: "folder_review_pro", processor_plan: "pro", name: "Pro", status: "active", quantity: 1)
    get onboarding_path

    assert_select '[data-course-file-picker-target="reviewCapacity"]' do
      assert_select "p", text: /Your Pro plan includes 25 files per course./
      assert_select "a", count: 0
    end
  end

  test "returning user is sent home" do
    sign_in_as users(:ada)

    get onboarding_path

    assert_redirected_to home_path
  end

  test "material polling offers the first lesson when preparation finishes" do
    course = start_course
    material = create_material(course, status: :processing)

    get onboarding_path
    assert_select 'turbo-frame#onboarding_materials[data-controller="refresh-frame"]' do
      assert_select ".onboarding-actions button[disabled]", text: "Continue"
    end

    material.update!(status: :ready)
    get onboarding_path, headers: { "Turbo-Frame" => "onboarding_materials" }

    assert_select "turbo-frame#onboarding_materials" do
      assert_select '[data-controller="refresh-frame"]', count: 0
      assert_select ".onboarding-actions button[disabled]", count: 0
      assert_select "form[action='#{onboarding_completion_path}'][data-turbo-frame='_top'] button", text: "Prepare my first lesson"
      assert_select "a[href='#{onboarding_path(step: 1)}'][data-turbo-frame='_top']", text: "Back"
    end

    get onboarding_path(step: 3)
    assert_select "h2", text: "You’re ready to study."
  end

  test "uploading in onboarding replaces the shelf and picker without a page reload" do
    course = start_course

    post course_materials_path(course), params: {
      return_to: "onboarding",
      files: [ fixture_file_upload("notes.txt", "text/plain") ]
    }, as: :turbo_stream

    assert_response :success
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    material = course.materials.sole
    assert_select 'turbo-stream[action="replace"][target="onboarding_materials"]' do
      assert_select "turbo-frame#onboarding_materials[data-refresh-frame-url-value='#{onboarding_path}'][data-controller='refresh-frame']"
      assert_select ".onboarding-material", count: 1
      assert_select "#material_#{material.id}[data-controller='reveal']"
    end
    assert_select 'turbo-stream[action="update"][target="onboarding_upload_extras"]'
    assert_select "turbo-stream[action='replace'][target='onboarding_upload_course_#{course.id}']" do
      assert_select "form#onboarding_upload_course_#{course.id} .coursework-picker--compact"
    end
    assert_select 'turbo-stream[action="replace"][target="onboarding_material_count"]' do
      assert_select "#onboarding_material_count", text: "1 file · first lesson after step 2"
    end
  end

  test "a refused onboarding upload answers inside the picker" do
    course = start_course

    post course_materials_path(course), params: {
      return_to: "onboarding",
      files: [ fixture_file_upload("README.md", "application/octet-stream") ]
    }, as: :turbo_stream

    assert_response :success
    assert_empty course.materials.reload
    assert_select "turbo-stream[action='replace'][target='onboarding_upload_course_#{course.id}']" do
      assert_select ".onboarding-upload-error", text: /README.md: must be a PDF/
    end
  end

  test "material covers appear when the file has a preview" do
    course = start_course
    slides = create_material_from_fixture(course, "lecture_deck.pptx", status: :ready)
    PrepareMaterialPreviewJob.perform_now(slides)

    get onboarding_path

    assert_select "#material_#{slides.id} img.onboarding-material-cover-image[src*='representations']"
    assert_select "#material_#{slides.id} .onboarding-material-cover-pulse", count: 0
  end

  test "batch uploads remain visible during material polling" do
    course = start_course
    post course_materials_path(course), params: {
      return_to: "onboarding",
      files: 2.times.map { fixture_file_upload("notes.txt", "text/plain") }
    }
    follow_redirect!
    assert_select "turbo-frame#onboarding_materials[data-refresh-frame-url-value='#{onboarding_path}'] .onboarding-material", count: 2

    frames = {
      onboarding_path => "onboarding_materials",
      course_path(course) => "materials_course_#{course.id}"
    }
    frames.each do |path, frame_id|
      2.times do
        get path, headers: { "Turbo-Frame" => frame_id }
        assert_response :success
        # Polling responses retain the frame without starting another eager request.
        assert_select "turbo-frame##{frame_id}[data-refresh-frame-url-value]", count: 0
        assert_select "turbo-frame##{frame_id}[src]", count: 0
        assert_select "turbo-frame##{frame_id}[data-controller='refresh-frame']" do
          course.materials.each { |material| assert_select "#material_#{material.id}" }
        end
      end
    end
  end

  test "uploaded material can be removed individually or all at once" do
    course = start_course
    uploaded = %i[ ready processing error ].map { |status| create_material(course, status: status) }

    get onboarding_path
    uploaded.each do |material|
      assert_select "form[action='#{material_path(material, return_to: 'onboarding')}']" do
        assert_select "button[aria-label='Remove #{material.filename}']"
      end
    end
    assert_select 'dialog[aria-labelledby="remove-coursework-title"]' do
      assert_select "form[action='#{destroy_all_course_materials_path(course, return_to: 'onboarding')}']"
    end

    delete material_path(uploaded.first, return_to: "onboarding")
    follow_redirect!
    assert_equal 2, course.materials.count
    assert_select ".onboarding-material", count: 2

    delete destroy_all_course_materials_path(course, return_to: "onboarding")
    follow_redirect!
    assert_select ".onboarding-material", count: 0
    assert_select ".onboarding-materials-tools", count: 0
    assert_select ".onboarding-actions a", text: "Continue without coursework"
  end

  test "deleting onboarding coursework updates in place with current counts and upload allowance" do
    course = start_course
    removed = create_material(course, status: :processing)
    kept = create_material(course, status: :ready)

    delete material_path(removed, return_to: "onboarding"), as: :turbo_stream

    assert_response :success
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    assert_select 'turbo-stream[action="replace"][target="onboarding_materials"]' do
      assert_select "#material_#{removed.id}", count: 0
      assert_select "#material_#{kept.id}", count: 1
      assert_select ".onboarding-materials-tools p", text: "1 file, organized by format."
      assert_select '[data-controller="refresh-frame"]', count: 0
      assert_select ".onboarding-actions button", text: "Prepare my first lesson"
    end
    assert_select "turbo-stream[action='replace'][target='onboarding_upload_course_#{course.id}']" do
      rule = JSON.parse(css_select("form#onboarding_upload_course_#{course.id}").sole["data-course-file-picker-rule-value"])
      assert_equal 9, rule["remaining"]
    end

    delete material_path(kept, return_to: "onboarding"), as: :turbo_stream

    assert_response :success
    assert_select 'turbo-stream[target="onboarding_materials"]' do
      assert_select ".onboarding-materials-tools", count: 0
      assert_select ".onboarding-actions a", text: "Continue without coursework"
    end
  end

  test "removing all onboarding coursework uses the same in-place update" do
    course = start_course
    create_material(course, status: :ready)

    delete destroy_all_course_materials_path(course, return_to: "onboarding"), as: :turbo_stream

    assert_response :success
    assert_empty course.materials.reload
    assert_select 'turbo-stream[action="replace"][target="onboarding_materials"]' do
      assert_select ".onboarding-material", count: 0
      assert_select ".onboarding-actions a", text: "Continue without coursework"
    end
    assert_select "turbo-stream[action='replace'][target='onboarding_upload_course_#{course.id}']" do
      assert_select "form#onboarding_upload_course_#{course.id} .coursework-picker:not(.coursework-picker--compact)"
    end
    assert_select 'turbo-stream[action="update"][target="onboarding_upload_extras"]' do
      assert_select ".onboarding-upload-note", text: /One file is enough/
    end
  end

  # A file that fails to prepare used to end the flow: Continue stayed disabled, completion
  # bounced straight back here, and the tile offered no way forward. The student has to be able
  # to retry the file or drop it, and either one has to lead somewhere.
  test "a failed file offers a retry and a way to continue without it" do
    course = start_course
    failed = create_material(course, filename: "broken.pptx", status: :error)
    failed.fail!(RuntimeError.new("Unsupported text in slide 12"))

    get onboarding_path

    assert_response :success
    assert_select "#material_#{failed.id}" do
      assert_select ".onboarding-material-error", /Couldn’t prepare this file/
      assert_select "form[action=?] button", material_retry_path(failed, return_to: "onboarding")
      assert_select "form[action=?] button", material_path(failed, return_to: "onboarding")
    end
    assert_select ".onboarding-actions button[disabled]", count: 0, text: /Continue/
    assert_select ".onboarding-actions a", text: /Continue without it/
  end

  test "retrying a failed file returns to the step it was started from" do
    course = start_course
    failed = create_material(course, filename: "broken.pptx", status: :error)
    failed.fail!(RuntimeError.new("Unsupported text in slide 12"))

    assert_changes -> { failed.reload.status }, from: "error", to: "pending" do
      post material_retry_path(failed, return_to: "onboarding")
    end

    assert_redirected_to onboarding_path
    assert_equal "Trying that source again.", flash[:notice]
  end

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

  test "continuing past a failed file reaches the last step" do
    course = start_course
    failed = create_material(course, status: :error)
    failed.fail!(RuntimeError.new("boom"))

    get onboarding_path(step: 3)

    assert_response :success
    assert_select "h2", "You’re ready to study."
  end

  test "a file that is still preparing does hold the last step" do
    course = start_course
    create_material(course, status: :processing)

    get onboarding_path(step: 3)

    assert_select "h2", "Start with one file."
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
