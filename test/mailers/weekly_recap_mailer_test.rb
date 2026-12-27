require "test_helper"

class WeeklyRecapMailerTest < ActionMailer::TestCase
  test "recap loads courses once for the url and both templates" do
    mail = nil
    assert_queries_match(/FROM "courses"/, count: 1) do
      mail = WeeklyRecapMailer.recap(users(:ada)).deliver_now
    end

    assert_includes mail.text_part.body.decoded, "Physics"
    assert_includes mail.html_part.body.decoded, "Physics"
  end
end
