require "test_helper"

class LessonRewardTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.utc(2026, 12, 2, 12)
    sign_in_as users(:ada)
    @user = users(:ada)
    @user.update!(study_timezone: "America/Argentina/Buenos_Aires", study_days: (0..6).to_a, study_minutes: 120)
    @first = create_ready_lesson(topic: "First lesson")
    @second = create_ready_lesson(topic: "Second lesson")
    [ @first, @second ].each { |lesson| lesson.study_session.update_column(:scheduled_on, Date.new(2026, 12, 2)) }
  end

  test "completing the last lesson of today opens the reward once" do
    patch study_session_path(@first.study_session, study_session: { completed: "1" }, return_to: "lesson")

    assert_redirected_to lesson_path(@first, anchor: "practice")
    follow_redirect!
    assert_select "dialog.lesson-reward", count: 0

    patch study_session_path(@second.study_session, study_session: { completed: "1" }, return_to: "lesson")

    assert_redirected_to lesson_path(@second, anchor: "practice", celebrate: "1")
    follow_redirect!
    assert_response :success
    assert_select "dialog.lesson-reward" do
      assert_select "h2", "All 2 of today's lessons, done."
      assert_equal [ "2", "30", "+120" ], css_select(".lesson-reward-stats strong").map { |node| node.text.strip }
      assert_select ".lesson-reward-week .is-studied", count: 1
      assert_select "button[data-action='lesson-progress#closeReward']", text: "Keep reading"
    end

    get lesson_path(@second)
    assert_select "dialog.lesson-reward", count: 0
  end
end
