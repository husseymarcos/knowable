require "test_helper"

class DesignSystemControllerTest < ActionDispatch::IntegrationTest
  test "returns not found outside local environments" do
    Rails.env.stub(:local?, false) do
      get "/design-system"
      assert_response :not_found
    end
  end
end
