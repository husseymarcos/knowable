require "test_helper"

class MagicLinksControllerTest < ActionDispatch::IntegrationTest
  test "confirmation signs the user in and redirects home" do
    user = users(:ada)
    user.update!(email_confirmed_at: nil)
    token = MagicLink.issue_for(user)

    get magic_link_path(token)
    assert_response :success
    refute user.reload.confirmed?, "opening the link must not confirm: email scanners do that"
    assert_empty user.sessions

    patch magic_link_path(token)

    assert_redirected_to home_path
    assert user.reload.confirmed?
    get home_path
    assert_response :success
  end

  test "confirmation adopts a pending email change" do
    user = users(:ada)
    session = user.sessions.create!(ip_address: "127.0.0.1", user_agent: "test")
    user.change_settings({ "email" => "new-ada@example.com", "current_password" => "password" }, current_session: session)

    patch magic_link_path(MagicLink.issue_for(user))

    assert_redirected_to home_path
    user.reload
    assert_equal "new-ada@example.com", user.email
    assert_nil user.unconfirmed_email
    assert user.confirmed?
    assert user.authenticate("password")
  end

  test "invalid confirmation link returns to login" do
    %i[ get patch ].each do |verb|
      public_send(verb, magic_link_path("invalid"))

      assert_redirected_to login_path
      assert_equal "That confirmation link is invalid or expired.", flash[:alert]
    end
  end
end
