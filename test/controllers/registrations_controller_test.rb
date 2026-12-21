require "test_helper"

class RegistrationsControllerTest < ActionDispatch::IntegrationTest
  test "signup creates an unconfirmed user and queues a confirmation email" do
    assert_enqueued_jobs 1, only: ActionMailer::MailDeliveryJob do
      post registration_path, params: { user: { name: "New User", email: "new@example.com", password: "secure-password" } }
    end

    assert_redirected_to login_path
    user = User.find_by!(email: "new@example.com")
    assert_equal "New User", user.name
    refute user.confirmed?
  end

  test "existing confirmed account is directed to sign in" do
    assert_no_enqueued_jobs only: ActionMailer::MailDeliveryJob do
      post registration_path, params: { user: { name: "Ada", email: users(:ada).email, password: "another-password" } }
    end

    assert_redirected_to login_path
    assert_equal "An account already exists with that email. Sign in instead.", flash[:alert]
  end

  test "re-registering an unconfirmed account replaces the password and revokes prior magic links" do
    user = users(:ada)
    user.update!(email_confirmed_at: nil)
    old_token = MagicLink.issue_for(user)

    assert_enqueued_jobs 1, only: ActionMailer::MailDeliveryJob do
      post registration_path, params: { user: { name: "Ada Reclaimed", email: user.email, password: "victim-password" } }
    end

    user.reload
    assert_equal "Ada Reclaimed", user.name
    assert user.authenticate("victim-password")
    refute user.authenticate("password")
    assert_equal 1, user.magic_links.count

    get magic_link_path(old_token)
    assert_redirected_to login_path
    assert_equal "That confirmation link is invalid or expired.", flash[:alert]
    refute user.reload.confirmed?
  end

  test "a confirmed account mid-email-change keeps its password" do
    user = users(:ada)
    session = user.sessions.create!(ip_address: "127.0.0.1", user_agent: "test")
    user.change_settings({ "email" => "new-ada@example.com", "current_password" => "password" }, current_session: session)

    assert_no_enqueued_jobs only: ActionMailer::MailDeliveryJob do
      post registration_path, params: { user: { name: "Attacker", email: "new-ada@example.com", password: "attacker-password" } }
    end

    assert_redirected_to login_path
    assert_equal "An account already exists with that email. Sign in instead.", flash[:alert]
    user.reload
    assert_equal "ada@example.com", user.email
    assert_equal "new-ada@example.com", user.unconfirmed_email
    assert user.authenticate("password")
    refute user.authenticate("attacker-password")
  end

  test "re-registering a legacy mid-email-change account does not overwrite the password" do
    user = users(:ada)
    user.sessions.create!(ip_address: "127.0.0.1", user_agent: "test")
    user.update!(email: "legacy-change@example.com", email_confirmed_at: nil)

    assert_no_enqueued_jobs only: ActionMailer::MailDeliveryJob do
      post registration_path, params: { user: { name: "Attacker", email: "legacy-change@example.com", password: "attacker-password" } }
    end

    assert_redirected_to login_path
    assert_equal "An account already exists with that email. Sign in instead.", flash[:alert]
    user.reload
    assert user.authenticate("password")
    refute user.authenticate("attacker-password")
  end
end
