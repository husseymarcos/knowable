require "test_helper"

class Materials::RetriesControllerTest < ActionDispatch::IntegrationTest
  setup { sign_in_as users(:ada) }

  test "another user's material is not found" do
    post material_retry_path(materials(:compilers_lecture))

    assert_response :not_found
  end
end
