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

  test "valid reset changes the password and signs out existing sessions" do
    user = users(:ada)
    user.sessions.create!(ip_address: "127.0.0.1", user_agent: "test")
    token = user.password_reset_token

    patch password_reset_path, params: { token: token, user: { password: "new-password", password_confirmation: "new-password" } }

    assert_redirected_to login_path
    assert user.reload.authenticate("new-password")
    assert_empty user.sessions
  end

  test "mismatched passwords explain why the reset failed" do
    patch password_reset_path, params: { token: users(:ada).password_reset_token, user: { password: "new-password", password_confirmation: "other-password" } }

    assert_response :unprocessable_content
    assert_select ".auth-card [role='alert']", text: "Password confirmation doesn't match Password"
  end

  test "expired reset link is rejected" do
    token = users(:ada).password_reset_token

    travel 16.minutes do
      get edit_password_reset_path(token: token)
    end

    assert_redirected_to new_password_reset_path
    assert_equal "That password reset link is invalid or expired.", flash[:alert]
  end
end
