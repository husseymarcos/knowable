require "test_helper"

class Summaries::SharesControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as users(:ada)
  end

  test "another user's summary is not found" do
    summary = summaries(:physics_summary)
    summary.update!(course: courses(:compilers))

    post summary_share_path(summary)

    assert_response :not_found
  end
end
