require "test_helper"

class Summaries::StatusesControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as users(:ada)
    @summary = summaries(:physics_summary)
  end

  test "another user's summary is not found" do
    sign_in_as users(:grace)

    get summary_status_path(@summary), as: :json

    assert_response :not_found
  end
end
