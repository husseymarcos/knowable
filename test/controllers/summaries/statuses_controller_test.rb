require "test_helper"

class Summaries::StatusesControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as users(:ada)
    @summary = summaries(:physics_summary)
  end

  test "reports that generation finished, with the page url" do
    get summary_status_path(@summary), as: :json

    assert_response :success
    assert_equal({ "done" => true, "url" => summary_url(@summary) }, response.parsed_body)
  end

  test "reports that generation has not finished yet" do
    summary = courses(:physics).summaries.create!(source_material_ids: [ materials(:physics_notes).id ])

    get summary_status_path(summary), as: :json

    assert_response :success
    assert_equal false, response.parsed_body.fetch("done")
  end

  test "another user's summary is not found" do
    sign_in_as users(:grace)

    get summary_status_path(@summary), as: :json

    assert_response :not_found
  end
end
