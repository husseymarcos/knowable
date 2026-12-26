require "test_helper"

class LearningPathTest < ActiveSupport::TestCase
  setup do
    @plan = courses(:physics).learning_path || courses(:physics).create_learning_path!(status: :ready)
  end

  test "sessions_around matches ordered_sessions for every session, unplaced last" do
    early = add_session("Early", position: 2)
    same_day_later = add_session("Same day later", position: 5)
    next_day = add_session("Next day", position: 1)
    unplaced_early = add_session("Unplaced early position", position: 0)
    unplaced_late = add_session("Unplaced late position", position: 9)
    place(early, Date.new(2026, 10, 6))
    place(same_day_later, Date.new(2026, 10, 6))
    place(next_day, Date.new(2026, 10, 7))
    place(unplaced_early, nil)
    place(unplaced_late, nil)
    ordered = @plan.ordered_sessions(@plan.study_sessions.to_a)

    assert_equal [ early, same_day_later, next_day, unplaced_early, unplaced_late ], ordered
    ordered.each_with_index do |session, index|
      previous, following = @plan.sessions_around(session)
      if index.positive?
        assert_equal ordered[index - 1].id, previous&.id, "previous of #{session.topic}"
      else
        assert_nil previous, "previous of #{session.topic}"
      end
      if ordered[index + 1]
        assert_equal ordered[index + 1].id, following&.id, "next of #{session.topic}"
      else
        assert_nil following, "next of #{session.topic}"
      end
    end
  end

  test "sessions_around returns nil neighbours at the first and last positions and for a lone session" do
    lone = add_session("Lone", position: 0)
    assert_equal [ nil, nil ], @plan.sessions_around(lone).map { |session| session&.id }

    second = add_session("Second", position: 1)
    place(lone, nil)
    place(second, Date.new(2026, 10, 6))
    assert_nil @plan.sessions_around(second).first
    assert_equal lone, @plan.sessions_around(second).last
    assert_equal second, @plan.sessions_around(lone).first
    assert_nil @plan.sessions_around(lone).last
  end

  test "sessions_around returns nil neighbours for a session outside the path" do
    mine = add_session("Mine", position: 0)
    place(mine, Date.new(2026, 10, 6))
    other_plan = courses(:compilers).learning_path || courses(:compilers).create_learning_path!(status: :ready)
    foreign = other_plan.study_sessions.create!(topic: "Foreign", position: 0, minutes: 15)

    assert_equal [ nil, nil ], @plan.sessions_around(foreign).map { |session| session&.id }
    assert_equal [ nil, nil ], @plan.sessions_around(mine, []).map { |session| session&.id }
  end

  test "sessions_around still works for an already loaded array of sessions" do
    first = add_session("First", position: 0)
    second = add_session("Second", position: 1)
    place(first, Date.new(2026, 10, 6))
    place(second, Date.new(2026, 10, 7))

    assert_equal [ nil, second.id ], @plan.sessions_around(first, @plan.study_sessions.to_a).map { |session| session&.id }
    assert_equal [ first.id, nil ], @plan.sessions_around(second, @plan.study_sessions.to_a).map { |session| session&.id }
  end

  private
    def add_session(topic, position:)
      @plan.study_sessions.create!(topic: topic, position: position, minutes: 15)
    end

    # Dates are set only after every session exists: creating a session lets the
    # schedule assign days, which would overwrite dates set one session at a time.
    def place(session, date)
      session.update_column(:scheduled_on, date)
    end
end
