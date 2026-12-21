require "test_helper"

class MagicLinksControllerTest < ActionDispatch::IntegrationTest
  test "confirmation signs the user in and redirects home" do
    user = users(:ada)
    user.update!(email_confirmed_at: nil)
    token = MagicLink.issue_for(user)

    get magic_link_path(token)

    assert_redirected_to home_path
    assert user.reload.confirmed?
    get home_path
    assert_response :success
  end

  test "confirmation adopts a pending email change" do
    user = users(:ada)
    session = user.sessions.create!(ip_address: "127.0.0.1", user_agent: "test")
    user.change_settings({ "email" => "new-ada@example.com", "current_password" => "password" }, current_session: session)

    get magic_link_path(MagicLink.issue_for(user))

    assert_redirected_to home_path
    user.reload
    assert_equal "new-ada@example.com", user.email
    assert_nil user.unconfirmed_email
    assert user.confirmed?
    assert user.authenticate("password")
  end

  test "invalid confirmation link returns to login" do
    get magic_link_path("invalid")

    assert_redirected_to login_path
    assert_equal "That confirmation link is invalid or expired.", flash[:alert]
  end

  test "confirmation works for a legacy account without a password" do
    user = User.new(email: "legacy@example.com", name: "Legacy User")
    user.save!(validate: false)

    get magic_link_path(MagicLink.issue_for(user))

    assert_redirected_to onboarding_path
    assert user.reload.confirmed?
  end

  test "confirmation sends a new user to onboarding" do
    user = User.create!(name: "New Student", email: "new-student@example.com", password: "password")

    get magic_link_path(MagicLink.issue_for(user))

    assert_redirected_to onboarding_path
  end
end
