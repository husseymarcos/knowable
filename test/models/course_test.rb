require "test_helper"

class CourseTest < ActiveSupport::TestCase
  test "card counts keep collections independent and count only ready summaries" do
    course = courses(:physics)
    Material.insert_all!([{ course_id: course.id, status: "pending" }])
    Summary.insert_all!([
      { course_id: course.id, status: "ready" },
      { course_id: course.id, status: "pending" }
    ])

    counts = course.user.courses.with_card_counts.find(course.id)

    assert_equal 3, counts.materials_count
    assert_equal 2, counts.ready_summaries_count
    assert_equal [course.id], course.user.courses.with_card_counts.map(&:id)
  end

  test "card counts include courses with either or both collections empty" do
    course = courses(:compilers)
    counts = Course.with_card_counts.find(course.id)
    assert_equal 1, counts.materials_count
    assert_equal 0, counts.ready_summaries_count

    course_id = Course.insert_all!([{ user_id: course.user_id, name: "Empty course" }]).rows.first.first
    course = Course.find(course_id)
    counts = Course.with_card_counts.find(course.id)
    assert_equal 0, counts.materials_count
    assert_equal 0, counts.ready_summaries_count

    Summary.insert_all!([{ course_id: course.id, status: "ready" }])
    counts = Course.with_card_counts.find(course.id)
    assert_equal 0, counts.materials_count
    assert_equal 1, counts.ready_summaries_count
  end

  test "meeting links allow only full web URLs and are optional" do
    course = users(:ada).courses.new(name: "Remote physics", remote: true)
    assert course.valid?
    assert_nil course.meeting_link

    ["javascript:alert(1)", "data:text/html,test", "//meet.google.com/room", "https://", "https://user:password@example.com", "https://invalid host"].each do |url|
      course.meeting_url = url
      assert_not course.valid?, url
      assert course.errors[:meeting_url].any?, url
    end

    course.meeting_url = "  https://meet.google.com/abc-defg-hij  "
    assert course.valid?
    assert_equal "https://meet.google.com/abc-defg-hij", course.meeting_link
    course.remote = false
    assert_nil course.meeting_link
  end

  test "accepts nil, blank, and every offered color" do
    course = users(:ada).courses.new(name: "Physics", color: "")
    assert_nil course.color
    assert course.valid?, course.errors.full_messages.to_sentence

    Course::COLORS.each_key do |color|
      course.color = color
      assert course.valid?, course.errors.full_messages.to_sentence
    end
  end
end
