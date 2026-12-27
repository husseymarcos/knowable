require "test_helper"

class Materials::RetriesControllerTest < ActionDispatch::IntegrationTest
  setup { sign_in_as users(:ada) }

  test "retrying an onboarding PowerPoint re-enqueues its preview job" do
    course = courses(:physics)
    upload = Rack::Test::UploadedFile.new(StringIO.new("x" * 64), Material::Intake::PPTX_TYPE, true, original_filename: "lecture.pptx")
    material = Material::Intake.new(course).submit([ upload ], preview: true).materials.first
    material.update!(status: :error)

    assert_enqueued_jobs 1, only: PrepareMaterialPreviewJob do
      post material_retry_path(material, return_to: "onboarding")
    end

    assert_redirected_to onboarding_path
  end

  test "another user's material is not found" do
    post material_retry_path(materials(:compilers_lecture))

    assert_response :not_found
  end
end
