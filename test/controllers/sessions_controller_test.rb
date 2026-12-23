require "test_helper"

class SessionsControllerTest < ActionDispatch::IntegrationTest
  test "confirmed user can sign in with email and password" do
    post session_path, params: { email: users(:ada).email, password: "password" }

    assert_redirected_to home_path
    get home_path
    assert_response :success
  end

  test "confirmed user without a course resumes onboarding" do
    user = User.create!(name: "New Student", email: "new-login@example.com", password: "password", email_confirmed_at: Time.current)

    post session_path, params: { email: user.email, password: "password" }

    assert_redirected_to onboarding_path
  end

  test "unconfirmed user cannot sign in" do
    users(:ada).update!(email_confirmed_at: nil)
    post session_path, params: { email: users(:ada).email, password: "password" }

    assert_redirected_to login_path
    assert_equal "Please confirm your email before signing in.", flash[:alert]
  end

  test "a refused sign-in explains why inside the card" do
    post session_path, params: { email: users(:ada).email, password: "not-it" }
    follow_redirect!

    assert_select ".auth-panel:not([hidden]) [role='alert']", text: "Email or password is incorrect.", count: 1
    assert_select "[role='alert']", count: 1
  end

  test "expired session signs the user out" do
    sign_in_as users(:ada)
    users(:ada).sessions.update_all(created_at: (Session::LIFETIME + 1.day).ago)

    get home_path

    assert_redirected_to login_path(return_to: home_path)
  end

  test "signing out destroys the session and redirects home" do
    sign_in_as users(:ada)
    session_id = users(:ada).sessions.last.id

    delete session_path

    assert_redirected_to root_path
    assert_equal "You are signed out.", flash[:notice]
    assert_nil Session.find_by(id: session_id)
  end
end
