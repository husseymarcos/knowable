require "test_helper"

class SessionsControllerTest < ActionDispatch::IntegrationTest
  test "unconfirmed user cannot sign in" do
    users(:ada).update!(email_confirmed_at: nil)
    post session_path, params: { email: users(:ada).email, password: "password" }

    assert_redirected_to login_path
    assert_equal "Please confirm your email before signing in.", flash[:alert]
  end

  test "expired session signs the user out" do
    sign_in_as users(:ada)
    users(:ada).sessions.update_all(created_at: (Session::LIFETIME + 1.day).ago)

    get home_path

    assert_redirected_to login_path(return_to: home_path)
  end
end
