require "test_helper"

class Materials::RetriesControllerTest < ActionDispatch::IntegrationTest
  setup { sign_in_as users(:ada) }

  test "owner can restart failed material processing" do
    material = materials(:failed_physics_notes)

    assert_changes -> { material.reload.status }, from: "error", to: "pending" do
      post material_retry_path(material)
    end

    assert_redirected_to home_path
  end

  test "another user's material is not found" do
    post material_retry_path(materials(:compilers_lecture))

    assert_response :not_found
  end
end
