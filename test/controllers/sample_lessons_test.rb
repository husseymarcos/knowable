require "test_helper"

class SampleLessonsTest < ActionDispatch::IntegrationTest
  test "visitors can explore every prepared lesson and practice without an account or generation" do
    samples = SampleLesson.all
    assert_includes samples.map { |lesson| lesson.fetch("slug") }, "big-o"
    assert_no_difference ["Lesson.count", "LessonRevision.count", "Attempt.count", "Course.count"] do
      assert_no_enqueued_jobs do
        samples.each do |lesson|
          get sample_lesson_path(topic: lesson.fetch("slug"))
          assert_response :success
          assert_select "h1", text: lesson.fetch("title"), count: 1
          assert_select ".lesson-document section", minimum: 3
          assert_select ".lesson-practice textarea", count: lesson.fetch("exercises").size
          assert_select ".lesson-practice .practice-explanation", count: lesson.fetch("exercises").size
          assert_select ".lesson-practice form", count: 0
          assert_select "body[data-design=app] .app[data-controller~='nova'][data-controller~='sample-lesson'][data-controller~='app-shell']"
          assert_select "#nova-panel .nova-suggestions button[data-answer]", count: lesson.fetch("nova").size
          assert_select "#nova-panel form, #nova-panel textarea, #nova-panel input", count: 0
          assert_select "#reference .sample-reference dt", count: lesson.fetch("reference").size
          assert_select "#growth-lab", count: (lesson.fetch("slug") == "big-o" ? 1 : 0)
          assert_select ".topbar a[aria-current='page'], .topbar [aria-current='page']", text: /#{Regexp.escape(lesson.fetch("title"))}/
          assert_select "a[href=?]", signup_path
        end
      end
    end
  end

  test "unknown topics return not found" do
    get sample_lesson_path(topic: "not-a-lesson")
    assert_response :not_found
  end
end
