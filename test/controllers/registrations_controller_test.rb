require "test_helper"

class RegistrationsControllerTest < ActionDispatch::IntegrationTest
  test "signup creates an unconfirmed user and queues a confirmation email" do
    assert_enqueued_jobs 1, only: ActionMailer::MailDeliveryJob do
      post registration_path, params: { user: { name: "New User", email: "new@example.com", password: "secure-password" } }
    end

    assert_redirected_to registration_path
    user = User.find_by!(email: "new@example.com")
    assert_equal "New User", user.name
    refute user.confirmed?

    follow_redirect!
    assert_select "h1", "Check your email"
    assert_select ".auth-letter-address", "new@example.com"
    assert_select ".auth-letter-edit[hidden]"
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

  test "check your email needs a signup from this browser" do
    get registration_path
    assert_redirected_to signup_path

    assert_no_enqueued_jobs(only: ActionMailer::MailDeliveryJob) { post resend_registration_path }
    assert_redirected_to signup_path
  end

  test "a mistyped address can be corrected, and its link stops working" do
    sign_up "adda@example.com"
    user = User.find_by!(email: "adda@example.com")
    old_token = MagicLink.issue_for(user)

    assert_enqueued_jobs(1, only: ActionMailer::MailDeliveryJob) { correct_to "ada.new@example.com" }

    assert_redirected_to registration_path
    assert_equal "ada.new@example.com", user.reload.email
    patch magic_link_path(old_token)
    refute user.reload.confirmed?, "whoever owns the mistyped address must not confirm the new one"
  end

  test "correcting to an address with an account changes nothing" do
    sign_up "new@example.com"

    assert_no_enqueued_jobs(only: ActionMailer::MailDeliveryJob) { correct_to users(:ada).email }

    assert_match "already exists", flash[:alert]
    assert User.exists?(email: "new@example.com")
  end

  test "correcting to an address from an earlier unfinished signup replaces it" do
    earlier = User.create!(name: "New", email: "right@example.com", password: "secure-password")
    sign_up "wrong@example.com"
    user = User.find_by!(email: "wrong@example.com")

    correct_to "right@example.com"

    assert_equal "right@example.com", user.reload.email
    refute User.exists?(earlier.id)
  end

  test "an invalid correction is explained and sends nothing" do
    sign_up "new@example.com"
    token = MagicLink.issue_for(User.find_by!(email: "new@example.com"))

    assert_no_enqueued_jobs(only: ActionMailer::MailDeliveryJob) { correct_to "nope" }

    assert_redirected_to registration_path
    assert_match "Email is invalid", flash[:alert]
    assert MagicLink.find_usable(token), "the link already sent still works"
  end

  test "correcting the address needs the bot check, sending again does not" do
    sign_up "new@example.com"

    with_turnstile(human: false) do
      assert_no_enqueued_jobs(only: ActionMailer::MailDeliveryJob) { correct_to "stranger@example.com" }
      assert_redirected_to registration_path
      assert_enqueued_jobs(1, only: ActionMailer::MailDeliveryJob) { post resend_registration_path }
    end
  end

  test "sending again counts towards the address's three emails a day" do
    with_rate_limit_cache do
      assert_enqueued_jobs 3, only: ActionMailer::MailDeliveryJob do
        sign_up "new@example.com"
        3.times { post resend_registration_path }
      end
      assert_redirected_to registration_path
      assert_match "already sent that address", flash[:alert]
    end
  end

  test "someone else signing up with the address takes the page away" do
    sign_up "shared@example.com"
    open_session do |other|
      other.post registration_path, params: { user: { name: "Owner", email: "shared@example.com", password: "another-password" } }
    end

    correct_to "attacker@example.com"

    assert_redirected_to signup_path
    assert User.exists?(email: "shared@example.com")
  end

  test "after confirming somewhere else, check your email leads to sign in" do
    sign_up "new@example.com"
    User.find_by!(email: "new@example.com").confirm_email!

    get registration_path

    assert_redirected_to login_path
    assert_match "Your email is confirmed", flash[:notice]
  end

  private
    def correct_to(email)
      patch registration_path, params: { user: { email: email }, Turnstile::FIELD => "token" }
    end

    def sign_up(email)
      post registration_path, params: { user: { name: "New", email: email, password: "secure-password" }, Turnstile::FIELD => "token" }
    end
end
