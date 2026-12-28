require "test_helper"

class MaterialsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:ada)
    @course = courses(:physics)
    sign_in_as @user
  end

  test "uploading a PDF from Path saves it and queues processing" do
    pdf = "long_lecture.pdf"

    assert_enqueued_with(job: GenerateJob) do
      post course_materials_path(@course), params: {
        return_to: "path",
        files: [ file_fixture_upload(pdf, "application/pdf") ]
      }, headers: { "Accept" => "text/vnd.turbo-stream.html, text/html" }
    end

    assert_response :see_other
    assert_redirected_to course_path(@course)
    assert_equal "Material added.", flash[:notice]
    material = @course.materials.reverse_chronologically.first
    assert_equal "PDF", material.file_type
    assert_equal pdf, material.filename
    assert_equal file_fixture(pdf).binread, material.file.download
  end

  test "a PowerPoint uploaded outside onboarding enqueues no preview job" do
    assert_no_enqueued_jobs only: PrepareMaterialPreviewJob do
      post course_materials_path(@course), params: {
        return_to: "path",
        files: [ file_fixture_upload("lecture_deck.pptx", Material::Intake::PPTX_TYPE) ]
      }
    end

    assert_redirected_to course_path(@course)
  end

  test "a PowerPoint uploaded from onboarding over turbo stream enqueues a preview job" do
    assert_enqueued_jobs 1, only: PrepareMaterialPreviewJob do
      post course_materials_path(@course), params: {
        return_to: "onboarding",
        files: [ file_fixture_upload("lecture_deck.pptx", Material::Intake::PPTX_TYPE) ]
      }, headers: { "Accept" => "text/vnd.turbo-stream.html, text/html" }
    end

    assert_response :success
  end

  test "a PowerPoint uploaded from onboarding without turbo enqueues a preview job" do
    assert_enqueued_jobs 1, only: PrepareMaterialPreviewJob do
      post course_materials_path(@course), params: {
        return_to: "onboarding",
        files: [ file_fixture_upload("lecture_deck.pptx", Material::Intake::PPTX_TYPE) ]
      }
    end

    assert_redirected_to onboarding_path
  end

  # The rule behind these lives in Material::Intake and is tested there. What only a controller can
  # prove is that the upload button's door refuses a whole batch and tells the student why.

  test "upload rolls back the whole batch when a file is invalid" do
    assert_no_difference -> { @course.materials.count } do
      post course_materials_path(@course), params: {
        files: [ fixture_file_upload("notes.txt", "text/plain"), fixture_file_upload("notes.txt", "image/png") ]
      }
    end

    assert_redirected_to course_path(@course, tab: "materials")
    assert_includes flash[:alert], "notes.txt"
    assert_includes flash[:alert], "PDF, DOCX, PPTX, Markdown, or text file"
  end

  test "PDF citations preserve the page through the file redirect" do
    material = create_material_from_fixture(@course, "long_lecture.pdf")

    get material_path(material, page: 3)

    assert_response :redirect
    assert_equal "page=3", URI.parse(response.location).fragment

    get material_path(material, page: "3&zoom=500")
    assert_nil URI.parse(response.location).fragment

    get material_path(create_material(@course), page: 3)
    assert_nil URI.parse(response.location).fragment
  end

  test "citations cannot open another user's material" do
    get material_path(materials(:compilers_lecture), page: 2)

    assert_response :not_found
  end

  test "a user cannot delete another user's material" do
    material = materials(:compilers_lecture)
    assert_no_difference -> { Material.count } do
      delete material_path(material)
    end

    assert_response :not_found
  end

  test "owner can remove all coursework without deleting other courses' materials" do
    create_material(@course, status: :processing)
    other_material = materials(:compilers_lecture)

    delete destroy_all_course_materials_path(@course), params: { return_to: "onboarding" }

    assert_redirected_to onboarding_path
    assert_empty @course.materials.reload
    assert_empty @course.material_chunks.reload
    assert Material.exists?(other_material.id)
    assert Course.exists?(@course.id)
  end

  # Display threading only: the turbo-stream uploader reuses the plan and room computed from
  # the loaded materials, so it adds one plan lookup (shared by both folder-capacity
  # partials) and no materials recount. The other plan reads are enforcement and tracking
  # outside display: Intake#submit under its lock, the AI budget check on enqueue, and the
  # material_uploaded event (budget and tracking share the memoized loaded user).
  # Intake itself still reads fresh.
  test "onboarding turbo upload threads plan and remaining into the uploader for display" do
    sql = []
    counter = ->(event) { sql << event.payload[:sql].to_s if event.payload[:name] != "SCHEMA" }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") do
      post course_materials_path(@course), params: {
        return_to: "onboarding",
        files: [ fixture_file_upload("notes.txt", "text/plain") ]
      }, headers: { "Accept" => "text/vnd.turbo-stream.html, text/html" }
    end

    assert_response :success
    plan_lookups = sql.select { |query| query.include?(%(FROM "pay_subscriptions")) }
    assert_equal 3, plan_lookups.size, "expected submit, one memoized read for budget and tracking, and one display plan read, ran: #{plan_lookups.inspect}"
    material_counts = sql.select { |query| query.match?(/COUNT\(.*FROM "materials"/) }
    assert_equal 1, material_counts.size, "expected only the submit recount, ran: #{material_counts.inspect}"
    assert_equal @user.plan.remaining_for(:materials, current: @course.materials.count), CGI.unescapeHTML(response.body)[/"remaining":(\d+)/, 1].to_i
  end

  # The refuse door holds no loaded materials, so it computes the plan and room once (one
  # COUNT) and threads both in; the picker and capacity partials then add neither. The second
  # COUNT is Intake#refused_result's enforcement read. Intake itself still reads fresh.
  test "onboarding turbo refusal threads an explicit plan and remaining into the uploader" do
    sql = []
    counter = ->(event) { sql << event.payload[:sql].to_s if event.payload[:name] != "SCHEMA" }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") do
      post course_materials_path(@course), params: {
        return_to: "onboarding",
        files: [ fixture_file_upload("notes.txt", "image/png") ]
      }, headers: { "Accept" => "text/vnd.turbo-stream.html, text/html" }
    end

    assert_response :success
    assert_includes response.body, "onboarding-upload-error"
    plan_lookups = sql.select { |query| query.include?(%(FROM "pay_subscriptions")) }
    assert_equal 1, plan_lookups.size, "expected one plan lookup for the refusal compute, ran: #{plan_lookups.inspect}"
    material_counts = sql.select { |query| query.match?(/COUNT\(.*FROM "materials"/) }
    assert_equal 2, material_counts.size, "expected intake and refusal counts only, ran: #{material_counts.inspect}"
    assert_equal @user.plan.remaining_for(:materials, current: @course.materials.count), CGI.unescapeHTML(response.body)[/"remaining":(\d+)/, 1].to_i
  end

  test "a user cannot remove all coursework from another user's course" do
    assert_no_difference -> { Material.count } do
      delete destroy_all_course_materials_path(courses(:compilers))
    end

    assert_response :not_found
  end
end
