require "test_helper"

class Summaries::RetriesControllerTest < ActionDispatch::IntegrationTest
  setup { sign_in_as users(:ada) }

  test "owner can restart failed summary generation" do
    summary = summaries(:failed_physics_summary)

    assert_changes -> { summary.reload.status }, from: "error", to: "pending" do
      post summary_retry_path(summary)
    end

    assert_redirected_to home_path
  end

  test "another user's summary is not found" do
    summary = courses(:compilers).summaries.new(title: "Parsing", status: :error)
    summary.save!(validate: false)

    post summary_retry_path(summary)

    assert_response :not_found
  end
end
