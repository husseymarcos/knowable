require "test_helper"

class SessionsControllerTest < ActionDispatch::IntegrationTest
  test "a guest can visit login without a session query" do
    assert_queries_match(/FROM "sessions"/, count: 0) { get login_path }
    assert_response :success
  end

  test "an unsigned session id cannot sign in or trigger a session query" do
    cookies[:session_id] = users(:ada).sessions.create!.id.to_s

    assert_queries_match(/FROM "sessions"/, count: 0) { get login_path }
    assert_response :success
  end

  test "a valid signed session redirects away from login" do
    sign_in_as users(:ada)

    get login_path

    assert_redirected_to home_path
  end

  test "unconfirmed user cannot sign in" do
    users(:ada).update!(email_confirmed_at: nil)
    post session_path, params: { email: users(:ada).email, password: "password" }

    assert_redirected_to registration_path
    assert_equal "Please confirm your email before signing in.", flash[:alert]
    follow_redirect!
    assert_select ".auth-letter-address", users(:ada).email
  end

  test "expired session signs the user out" do
    sign_in_as users(:ada)
    users(:ada).sessions.update_all(created_at: (Session::LIFETIME + 1.day).ago)

    get home_path

    assert_redirected_to login_path(return_to: home_path)
  end
end
