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

  test "a signup that fails the bot check creates nothing and sends nothing" do
    with_turnstile(human: false) do
      assert_no_difference -> { User.count } do
        assert_no_enqueued_jobs(only: ActionMailer::MailDeliveryJob) { sign_up "new@example.com" }
      end
    end

    assert_redirected_to signup_path
    assert_match "check that you’re human", flash[:alert]
  end

  test "a signup that passes the bot check goes through" do
    with_turnstile(human: true) do
      assert_enqueued_jobs(1, only: ActionMailer::MailDeliveryJob) { sign_up "new@example.com" }
    end
  end

  test "one address gets at most three confirmation emails a day" do
    with_rate_limit_cache do
      assert_enqueued_jobs 3, only: ActionMailer::MailDeliveryJob do
        3.times { sign_up "victim@example.com" }
        sign_up " Victim@Example.com "
      end
      assert_match "already sent that address", flash[:alert]

      assert_enqueued_jobs(1, only: ActionMailer::MailDeliveryJob) { sign_up "other@example.com" }
    end
  end

  test "failed bot checks do not use up an address's emails" do
    with_rate_limit_cache do
      with_turnstile(human: false) { 4.times { sign_up "victim@example.com" } }

      assert_enqueued_jobs(1, only: ActionMailer::MailDeliveryJob) { sign_up "victim@example.com" }
    end
  end

  test "signups stop for everyone past the hourly site limit" do
    with_rate_limit_cache do
      Rails.cache.increment("rate-limit:registrations:site:all", RegistrationsController::SITE_HOURLY_LIMIT, expires_in: 1.hour)

      assert_no_enqueued_jobs(only: ActionMailer::MailDeliveryJob) { sign_up "new@example.com" }
      assert_redirected_to signup_path
      assert_match "a lot of signups", flash[:alert]
    end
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

  private
    def sign_up(email)
      post registration_path, params: { user: { name: "New", email: email, password: "secure-password" }, Turnstile::FIELD => "token" }
    end
end
