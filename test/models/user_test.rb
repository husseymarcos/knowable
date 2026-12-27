require "test_helper"

class UserTest < ActiveSupport::TestCase
  # Lemon Squeezy leaves a cancelled subscription on the record until ends_at, but Pay's `active`
  # scope only matches status "active". Reading that scope alone drops Pro the moment the
  # cancellation webhook lands, rather than when the period the student paid for runs out.
  test "a cancelled subscription keeps Pro until its paid period ends" do
    user = User.create!(name: "Canceller", email: "cancel@example.com", password: "password", email_confirmed_at: Time.current)
    subscription_for(user, status: :canceled, ends_at: 20.days.from_now)

    assert user.pro?, "a cancellation mid-period should not revoke the period already paid for"

    travel_to 21.days.from_now do
      refute user.reload.pro?, "once ends_at passes the account drops back to Free"
    end
  end

  test "states that were never paid do not grant Pro even with a future end date" do
    [ :incomplete, :unpaid, :past_due, :paused ].each do |status|
      user = User.create!(name: "State #{status}", email: "#{status}@example.com", password: "password", email_confirmed_at: Time.current)
      subscription_for(user, status: status, ends_at: 30.days.from_now)

      refute user.reload.pro?, "#{status} should not grant Pro"
    end
  end

  test "an active subscription and a trialing one both grant Pro" do
    user = User.create!(name: "Live", email: "live@example.com", password: "password", email_confirmed_at: Time.current)
    subscription_for(user, status: :active)
    assert user.reload.pro?

    trial = User.create!(name: "Trial", email: "trial@example.com", password: "password", email_confirmed_at: Time.current)
    subscription_for(trial, status: :trialing, trial_ends_at: 10.days.from_now)
    assert trial.reload.pro?, "a trialing subscription should grant Pro"
  end

  test "one live subscription is enough even alongside an expired one" do
    user = User.create!(name: "Both", email: "both@example.com", password: "password", email_confirmed_at: Time.current)
    subscription_for(user, status: :canceled, ends_at: 40.days.ago)
    subscription_for(user, status: :active)

    assert user.reload.pro?
  end

  test "pro? checks paid subscriptions once per loaded user instance" do
    user = User.create!(name: "Memo", email: "memo@example.com", password: "password", email_confirmed_at: Time.current)

    assert_queries_match(/pay_subscriptions/, count: 1) do
      refute user.pro?
      refute user.pro?
      assert_equal :free, user.plan.tier
    end

    subscription_for(user, status: :active)
    assert user.reload.pro?
  end

  test "course admission follows the account tier and existing course count" do
    user = users(:new_student)
    assert user.can_create_course?
    user.courses.create!(name: "Mechanics")
    refute user.can_create_course?
    upgrade_user(user)
    assert user.reload.can_create_course?
  end

  test "creating a course with a PowerPoint enqueues no preview job" do
    user = users(:new_student)
    upload = Rack::Test::UploadedFile.new(StringIO.new("x" * 64), Material::Intake::PPTX_TYPE, true, original_filename: "lecture.pptx")

    result = nil
    assert_no_enqueued_jobs only: PrepareMaterialPreviewJob do
      _course, result = user.create_course!({ name: "Mechanics" }, files: [ upload ])
    end
    assert result.accepted?
  end

  test "saved document allowance follows the account tier and current document count" do
    course = courses(:physics)
    assert course.user.can_create_summary?(course)
    course.summaries.create!(extra_request: "Third document")
    refute course.user.can_create_summary?(course)
    upgrade_user(course.user)
    assert course.user.reload.can_create_summary?(course)
  end

  test "Monday recap delivery includes the study plan and saved document count" do
    travel_to Time.zone.local(2026, 9, 7, 9) do
      assert_difference -> { ActionMailer::Base.deliveries.size }, 1 do
        perform_enqueued_jobs { User.deliver_weekly_recaps }
      end
    end

    mail = ActionMailer::Base.deliveries.last
    assert_equal [ users(:ada).email ], mail.to
    assert_includes mail.text_part.body.decoded, "Physics · 1 saved document ready"
    assert_includes mail.text_part.body.decoded, "Continue your study plan"
  end

  test "weekly recaps are not delivered on other days" do
    travel_to Time.zone.local(2026, 9, 8, 9) do
      assert_no_enqueued_jobs only: ActionMailer::MailDeliveryJob do
        User.deliver_weekly_recaps
      end
    end
  end

  test "changes email and requests confirmation without unconfirming the account" do
    user = users(:ada)
    session = user.sessions.create!(ip_address: "127.0.0.1", user_agent: "test")

    assert_enqueued_jobs 1, only: ActionMailer::MailDeliveryJob do
      result = user.change_settings({ "email" => "new-ada@example.com", "current_password" => "password" }, current_session: session)
      assert_equal :email_changed, result
    end

    user.reload
    assert_equal "ada@example.com", user.email
    assert_equal "new-ada@example.com", user.unconfirmed_email
    assert user.confirmed?
  end

  test "does not change email to an address another account uses" do
    user = users(:ada)
    session = user.sessions.create!(ip_address: "127.0.0.1", user_agent: "test")

    result = user.change_settings({ "email" => users(:grace).email, "current_password" => "password" }, current_session: session)

    refute result
    assert_includes user.errors[:unconfirmed_email], "is already taken"
    assert_equal "ada@example.com", user.reload.email
    assert_nil user.unconfirmed_email
  end

  test "protected changes require the current password" do
    user = users(:ada)
    session = user.sessions.create!(ip_address: "127.0.0.1", user_agent: "test")

    result = user.change_settings({ "email" => "new-ada@example.com", "current_password" => "wrong" }, current_session: session)

    refute result
    assert_equal "ada@example.com", user.reload.email
    assert_includes user.errors[:current_password], "is incorrect"
  end

  test "changes password and revokes other sessions" do
    user = users(:ada)
    session = user.sessions.create!(ip_address: "127.0.0.1", user_agent: "test")
    other_session = user.sessions.create!(ip_address: "127.0.0.1", user_agent: "other")

    result = user.change_settings({ "current_password" => "password", "password" => "new-password", "password_confirmation" => "new-password" }, current_session: session)

    assert_equal :password_changed, result
    assert user.reload.authenticate("new-password")
    assert_not Session.exists?(other_session.id)
    assert Session.exists?(session.id)
  end
end
