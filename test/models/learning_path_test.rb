require "test_helper"

class LearningPathTest < ActiveSupport::TestCase
  setup do
    @path = courses(:physics).create_learning_path!(status: :ready, material_ids: [])
  end

  test "ordered_sessions sorts sessions a caller already loaded into plan order" do
    first = session_at(id: 1, position: 0, scheduled_on: Date.current + 1)
    second = session_at(id: 2, position: 1, scheduled_on: Date.current)

    assert_equal [ second, first ], @path.ordered_sessions([ first, second ].reverse)
  end

  test "sessions_around returns the topics either side of a session" do
    first = session_at(id: 1, position: 0, scheduled_on: Date.current)
    middle = session_at(id: 2, position: 1, scheduled_on: Date.current + 1)
    last = session_at(id: 3, position: 2, scheduled_on: Date.current + 2)
    sessions = [ first, middle, last ]

    assert_equal [ nil, middle ], @path.sessions_around(first, sessions)
    assert_equal [ first, last ], @path.sessions_around(middle, sessions)
    assert_equal [ middle, nil ], @path.sessions_around(last, sessions)
  end

  private
    def session_at(id:, position:, scheduled_on:)
      StudySession.new(id: id, position: position, topic: "Topic #{position}", minutes: 15, scheduled_on: scheduled_on)
    end
end
