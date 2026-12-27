require "test_helper"

class SettingsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:ada)
    sign_in_as @user
  end

  test "study availability lives in settings and saves there" do
    get home_path
    assert_select "form[action='#{study_preferences_path}']", count: 0
    @user.update!(study_timezone: "America/Argentina/Buenos_Aires")
    get settings_path
    assert_select "img.desk-nova[src*='nova/puzzle']", count: 1
    assert_select "input[type='hidden'][name='user[study_timezone]'][value='America/Argentina/Buenos_Aires']", count: 1
    assert_select "select[name='user[study_timezone]']", count: 0
    assert_select "input[type='number'][name='user[study_minutes]']", count: 0
    assert_select "input[type='radio'][name='user[study_minutes]']", count: 4
    assert_select "form[action='#{study_preferences_path}']", count: 1
    patch study_preferences_path, params: { user: { study_minutes: 45, study_days: [1, 3, 5], study_timezone: "America/Argentina/Buenos_Aires" } }
    assert_redirected_to settings_path
    assert_equal 45, @user.reload.study_minutes
    assert_equal [1, 3, 5], @user.study_days
    assert_equal "America/Argentina/Buenos_Aires", @user.study_timezone
    patch study_preferences_path, params: { user: { study_minutes: 999, study_days: [1] } }
    assert_redirected_to settings_path
    assert_equal 45, @user.reload.study_minutes
  end

  test "schedule preserves an existing pace and rejects an unknown detected timezone" do
    @user.update!(study_minutes: 37, study_timezone: "America/Argentina/Buenos_Aires")
    get settings_path
    assert_select "input[type='radio'][name='user[study_minutes]'][value='37'][checked]", count: 1
    assert_select ".study-week-picker .study-days-picker", count: 1
    patch study_preferences_path, params: { user: { study_minutes: 30, study_days: [1], study_timezone: "Unknown/Timezone" } }
    assert_equal 37, @user.reload.study_minutes
    assert_equal "America/Argentina/Buenos_Aires", @user.study_timezone
  end

  test "invalid update renders errors" do
    patch settings_path, params: { user: { email: "new-ada@example.com", current_password: "wrong-password" } }

    assert_response :unprocessable_content
    assert_equal "ada@example.com", @user.reload.email
  end

  test "email error opens only the email disclosure" do
    patch settings_path, params: { user: { email: "new-ada@example.com", current_password: "wrong-password" } }

    assert_response :unprocessable_content
    assert_select "#settings-email-disclosure[open]", count: 1
    assert_select "#settings-password-disclosure[open]", count: 0
  end

  test "password error opens only the password disclosure" do
    patch settings_path, params: { user: { current_password: "wrong-password", password: "new-password-123", password_confirmation: "new-password-123" } }

    assert_response :unprocessable_content
    assert_select "#settings-password-disclosure[open]", count: 1
    assert_select "#settings-email-disclosure[open]", count: 0
  end
end
