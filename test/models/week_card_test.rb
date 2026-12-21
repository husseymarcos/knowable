require "test_helper"

class WeekCardTest < ActiveSupport::TestCase
  setup do
    @user = users(:ada)
    @user.update!(study_timezone: "America/Argentina/Buenos_Aires", study_days: [0, 1, 2, 3, 4, 5, 6], study_minutes: 60)
    @course = courses(:physics)
    @path = @course.create_learning_path!(status: :ready)
  end

  test "opens one entry per day up to today and keeps later days closed" do
    travel_to Time.utc(2026, 10, 7, 12)
    card = WeekCard.new(@user, today: Date.new(2026, 10, 7))

    assert_equal (Date.new(2026, 10, 5)..Date.new(2026, 10, 11)).to_a, card.days
    assert_equal [Date.new(2026, 10, 5)], card.entries.map(&:day)
    assert card.open?(Date.new(2026, 10, 7))
    assert_not card.open?(Date.new(2026, 10, 8))
  end

  test "each weekday draws on a different record and falls back once to how far the student has come" do
    travel_to Time.utc(2026, 10, 11, 12)
    @path.study_sessions.create!(position: 0, topic: "Vectors", minutes: 15, completed_at: 20.days.ago)
    @path.study_sessions.create!(position: 1, topic: "Forces", minutes: 20, completed_at: 1.day.ago)
    @course.learning_records.create!(kind: "needs_practice", insight: "Mixes up mass and weight.")
    @course.learning_records.create!(kind: "demonstrated", insight: "Draws a clean free-body diagram.")

    entries = WeekCard.new(@user, today: Date.new(2026, 10, 11), recall: nil).entries.index_by(&:day)

    assert_equal [Date.new(2026, 10, 5), Date.new(2026, 10, 6), Date.new(2026, 10, 8), Date.new(2026, 10, 10), Date.new(2026, 10, 11)], entries.keys
    assert_equal :week, entries[Date.new(2026, 10, 5)].kind
    assert_equal :distance, entries[Date.new(2026, 10, 6)].kind, "no recall question, so the day falls back"
    assert_equal "2 lessons done", entries[Date.new(2026, 10, 6)].title
    assert_equal "Two weeks ago it was 1.", entries[Date.new(2026, 10, 6)].body
    assert_equal "Mixes up mass and weight.", entries[Date.new(2026, 10, 8)].title
    assert_equal @course, entries[Date.new(2026, 10, 8)].course
    assert_equal "Draws a clean free-body diagram.", entries[Date.new(2026, 10, 10)].title
    assert_equal :ahead, entries[Date.new(2026, 10, 11)].kind
  end

  test "a brand-new student sees no lessons-done entry" do
    travel_to Time.utc(2026, 10, 7, 12)

    entries = WeekCard.new(@user, today: Date.new(2026, 10, 7), recall: nil).entries

    assert_empty entries.select { |entry| entry.kind == :distance }
    assert_not_includes entries.map(&:title), "0 lessons done"
  end

  test "a course card counts only that course and leaves out another course's recall" do
    travel_to Time.utc(2026, 10, 7, 12)
    other = @user.courses.create!(name: "Week card chemistry")
    other_path = other.learning_path.tap { _1.update!(status: :ready) }
    other_path.study_sessions.create!(position: 0, topic: "Moles", minutes: 15, completed_at: 1.day.ago)
    @path.study_sessions.create!(position: 0, topic: "Vectors", minutes: 15, completed_at: 1.day.ago)
    recall = StudyDay::Recall.new(lesson: Struct.new(:course, :title).new(other, "Moles"), question: "What is a mole?", answer: nil, index: 0)

    entries = WeekCard.new(@user, today: Date.new(2026, 10, 7), course: @course, recall: recall).entries.index_by(&:day)

    assert_equal [Date.new(2026, 10, 5), Date.new(2026, 10, 6)], entries.keys
    assert_equal :distance, entries[Date.new(2026, 10, 6)].kind
    assert_equal "1 lesson done in Physics", entries[Date.new(2026, 10, 6)].title
  end

  test "hiding lasts the week it was hidden in and the card returns the next Monday" do
    @user.update!(week_card_hidden_on: Date.new(2026, 10, 7))

    assert_not WeekCard.new(@user, today: Date.new(2026, 10, 7)).visible?
    assert WeekCard.new(@user, today: Date.new(2026, 10, 4)).visible?
    assert WeekCard.new(@user, today: Date.new(2026, 10, 12)).visible?
  end
end
