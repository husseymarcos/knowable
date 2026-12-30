require "test_helper"

class PasswordResetsControllerTest < ActionDispatch::IntegrationTest
  test "registered email queues a password reset email" do
    assert_enqueued_jobs 1, only: ActionMailer::MailDeliveryJob do
      post password_reset_path, params: { email: users(:ada).email }
    end

    assert_redirected_to login_path
    assert_equal "If that email is registered, you’ll receive a password reset link shortly.", flash[:notice]
  end

  test "unknown email gets the same response without an email" do
    assert_no_enqueued_jobs only: ActionMailer::MailDeliveryJob do
      post password_reset_path, params: { email: "unknown@example.com" }
    end

    assert_redirected_to login_path
    assert_equal "If that email is registered, you’ll receive a password reset link shortly.", flash[:notice]
  end

  test "a request that fails the bot check sends nothing" do
    with_turnstile(human: false) do
      assert_no_enqueued_jobs(only: ActionMailer::MailDeliveryJob) { post password_reset_path, params: { email: users(:ada).email } }
    end

    assert_redirected_to new_password_reset_path
  end

  test "one address gets at most three reset emails an hour, without saying so" do
    with_rate_limit_cache do
      assert_enqueued_jobs 3, only: ActionMailer::MailDeliveryJob do
        4.times { post password_reset_path, params: { email: users(:ada).email } }
      end
      assert_equal "If that email is registered, you’ll receive a password reset link shortly.", flash[:notice]
    end
  end

  test "pages with a secret link leave analytics out" do
    Rails.application.config.x.stub(:posthog_enabled, true) do
      get login_path
      assert_includes response.body, "posthog.init"

      get edit_password_reset_path(token: users(:ada).password_reset_token)
      assert_response :success
      assert_not_includes response.body, "posthog.init"

      get magic_link_path(MagicLink.issue_for(users(:ada)))
      assert_response :success
      assert_not_includes response.body, "posthog.init"
    end
  end

  test "valid reset changes the password and signs out existing sessions" do
    user = users(:ada)
    user.sessions.create!(ip_address: "127.0.0.1", user_agent: "test")
    token = user.password_reset_token

    patch password_reset_path, params: { token: token, user: { password: "new-password", password_confirmation: "new-password" } }

    assert_redirected_to login_path
    assert user.reload.authenticate("new-password")
    assert_empty user.sessions
  end
end
