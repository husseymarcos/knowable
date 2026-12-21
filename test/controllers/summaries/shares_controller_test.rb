require "test_helper"

class Summaries::SharesControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as users(:ada)
  end

  test "owner can turn on sharing for a ready summary" do
    summary = summaries(:physics_summary)

    assert_changes -> { summary.reload.shared_at }, from: nil do
      post summary_share_path(summary)
    end

    assert_redirected_to summary_path(summary)
  end

  test "owner can turn off sharing" do
    summary = summaries(:physics_summary)
    summary.share!

    assert_changes -> { summary.reload.shared_at }, to: nil do
      delete summary_share_path(summary)
    end

    assert_redirected_to summary_path(summary)
  end

  test "another user's summary is not found" do
    summary = summaries(:physics_summary)
    summary.update!(course: courses(:compilers))

    post summary_share_path(summary)

    assert_response :not_found
  end
end
