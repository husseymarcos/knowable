require "test_helper"

class MaterialsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:ada)
    @course = courses(:physics)
    sign_in_as @user
  end

  test "owner can upload material to their course" do
    post course_materials_path(@course), params: {
      files: [ fixture_file_upload("notes.txt", "text/plain") ]
    }

    assert_redirected_to course_path(@course, tab: "materials")
    assert_equal "Material added.", flash[:notice]
    assert_equal "notes.txt", @course.materials.reverse_chronologically.first.filename
  end

  test "owner can upload a PowerPoint to their course" do
    post course_materials_path(@course), params: {
      files: [ file_fixture_upload("deck_with_blank_slides.pptx", Material::Intake::PPTX_TYPE) ]
    }

    assert_redirected_to course_path(@course, tab: "materials")
    material = @course.materials.reverse_chronologically.first
    assert_equal "PPTX", material.file_type
    assert_equal "deck_with_blank_slides.pptx", material.filename
    assert_equal file_fixture("deck_with_blank_slides.pptx").binread, material.file.download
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

  test "onboarding uploads return to onboarding" do
    post course_materials_path(@course), params: {
      return_to: "onboarding",
      files: [ fixture_file_upload("notes.txt", "text/plain") ]
    }

    assert_redirected_to onboarding_path
  end

  test "upload ignores empty file entries from the form" do
    post course_materials_path(@course), params: {
      files: [ "", fixture_file_upload("notes.txt", "text/plain") ]
    }

    assert_redirected_to course_path(@course, tab: "materials")
    assert_equal "notes.txt", @course.materials.reverse_chronologically.first.filename
  end

  # The rule behind these lives in Material::Intake and is tested there. What only a controller can
  # prove is that the upload button's door refuses a whole batch and tells the student why.
  test "upload is rejected when the course is at its file limit" do
    course = @course
    9.times { |i| create_material(course, filename: "file#{i}.txt") }

    assert_no_difference -> { course.materials.count } do
      post course_materials_path(course), params: {
        files: [ fixture_file_upload("notes.txt", "text/plain") ]
      }
    end

    assert_redirected_to course_path(course, tab: "materials")
    assert_equal "This course has reached its file limit.", flash[:alert]
  end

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

  test "an empty upload is refused with a reason rather than a bad request" do
    assert_no_difference -> { @course.materials.count } do
      post course_materials_path(@course), params: { files: [ "" ] }
    end

    assert_redirected_to course_path(@course, tab: "materials")
    assert_equal "Choose at least one file.", flash[:alert]
  end

  test "owner is redirected to the signed material endpoint" do
    material = create_material(@course)

    get material_path(material)

    assert_response :redirect
    assert_match %r{/rails/active_storage/blobs/redirect/}, response.location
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

  test "the materials tab offers file and folder pickers with the intake rule" do
    get course_path(@course, tab: "materials")

    assert_response :success
    assert_select "input[type=file][webkitdirectory]", count: 1
    assert_select "input[webkitdirectory][accept]", count: 0
    assert_includes response.body, Material::Intake::PPTX_TYPE

    rule = JSON.parse(CGI.unescapeHTML(response.body[/data-course-file-picker-rule-value="([^"]*)"/, 1]))

    assert_equal Material::Intake::ACCEPTED_TYPES, rule["mime_types"]
    assert_equal Material::Intake::ACCEPTED_EXTENSIONS, rule["extensions"]
    assert_equal Material::Intake::MAX_SIZE, rule["max_bytes"]
    assert_equal Material::Intake.for(@course).remaining_slots, rule["remaining"]
  end

  test "a user cannot delete another user's material" do
    material = materials(:compilers_lecture)
    assert_no_difference -> { Material.count } do
      delete material_path(material)
    end

    assert_response :not_found
  end

  test "owner can delete material from their course" do
    material = materials(:physics_notes)

    delete material_path(material)

    assert_redirected_to course_path(@course, tab: "materials")
    assert_not Material.exists?(material.id)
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

  test "a user cannot remove all coursework from another user's course" do
    assert_no_difference -> { Material.count } do
      delete destroy_all_course_materials_path(courses(:compilers))
    end

    assert_response :not_found
  end
end
