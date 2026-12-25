require "test_helper"

class SummariesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @course = courses(:physics)
    sign_in_as users(:ada)
  end

  test "another user's summary is not found" do
    summary = courses(:compilers).summaries.new(title: "Parsing", status: :ready)
    summary.save!(validate: false)

    get summary_path(summary)

    assert_response :not_found
  end
end
