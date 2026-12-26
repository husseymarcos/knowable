require "test_helper"

class PrepareLessonsJobTest < ActiveSupport::TestCase
  setup do
    @path = courses(:physics).create_learning_path!(status: :ready)
    @today = StudyClock.new(users(:ada)).today
  end

  test "prepares only lessons scheduled today or tomorrow" do
    today, tomorrow, later = schedule(
      [ "Today", @today ],
      [ "Tomorrow", @today + 1 ],
      [ "Later", @today + 2 ]
    )

    assert_difference "Lesson.count", 2 do
      PrepareLessonsJob.perform_now(@path)
    end

    assert today.reload.lesson.present?
    assert tomorrow.reload.lesson.present?
    assert_nil later.reload.lesson
  end

  test "repeated preparation creates only missing lessons for unfinished sessions" do
    prepared, missing, completed = schedule(
      [ "Prepared", @today ],
      [ "Missing", @today + 1 ],
      [ "Completed", @today, completed_at: Time.current ]
    )
    original_lesson = prepared.prepare_lesson!

    assert_difference "Lesson.count", 1 do
      PrepareLessonsJob.perform_now(@path)
    end

    assert_equal original_lesson, prepared.reload.lesson
    assert_equal "Missing", missing.reload.lesson.title
    assert_nil completed.reload.lesson

    assert_no_difference "Lesson.count" do
      PrepareLessonsJob.perform_now(@path)
    end
  end

  test "lessons_to_prepare_through finds only unfinished sessions missing a lesson by the date" do
    missing, prepared, completed, later = schedule(
      [ "Missing", @today ],
      [ "Prepared", @today ],
      [ "Completed", @today, completed_at: Time.current ],
      [ "Later", @today + 2 ]
    )
    prepared.prepare_lesson!

    assert_equal [ missing ], @path.lessons_to_prepare_through(@today + PrepareLessonsJob::PREFETCH_DAYS).to_a
  end

  test "a requested session is prepared on demand beyond the prefetch window" do
    requested = schedule([ "Later", @today + 5 ]).first

    assert_nil requested.reload.lesson
    assert_difference "Lesson.count", 1 do
      PrepareLessonsJob.perform_now(@path, requested)
    end
    assert requested.reload.lesson.present?
  end

  private
    def schedule(*rows)
      sessions = rows.each_with_index.map do |(topic, date, extra), position|
        @path.study_sessions.create!(position: position, topic: topic, minutes: 15, **(extra || {}))
      end
      sessions.each_with_index { |session, index| session.update_columns(scheduled_on: rows[index][1]) }
      sessions
    end
end
