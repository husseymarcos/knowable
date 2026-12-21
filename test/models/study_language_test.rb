require "test_helper"

class StudyLanguageTest < ActiveSupport::TestCase
  test "each course supplies its language to path lesson and summary generation" do
    requests = []
    adapter = Class.new(Ai::Client::FakeAdapter) do
      define_method(:chat) do |**args|
        requests << args
        super(**args)
      end
    end.new

    Ai::Client.with_adapter(adapter) do
      [[courses(:physics), "es"], [courses(:compilers), "en"]].each do |course, language|
        course.update!(language: language)
        material = create_material(course, status: :ready)
        material.material_chunks.create!(course: course, content: "Force changes motion.", position: 0)
        course.sync_learning_path!
        path = course.reload.learning_path
        path.generate!
        assert path.reload.ready?, path.error_message
        lesson = path.study_sessions.first.prepare_lesson!
        lesson.generate!
        assert lesson.reload.ready?, lesson.error_message
        summary = course.summaries.create!(extra_request: "Motion")
        summary.generate!
        assert summary.reload.ready?, summary.error_message
        assert_equal language, lesson.language
        assert_equal language, summary.language
        assert_equal 3, requests.size
        assert_equal %w[gpt-6-luna gpt-6-luna gpt-6-luna], requests.map { |request| request[:model] }
        requests.each { |request| assert_includes request[:instructions], "Course language: #{language}." }
        requests.clear
        course.update!(language: language == "es" ? "en" : "es")
        assert_equal language, lesson.reload.reading_language
        assert_equal language, summary.reload.reading_language
        message = lesson.nova_messages.new(base_revision: lesson.current_revision, request_text: "Explain this")
        Ai::Teaching.nova(message: message, section: lesson.document.section_html(0))
        attempt = lesson.attempts.new(lesson_revision: lesson.current_revision, exercise_index: 0, response_text: "Gravity", submission_token: SecureRandom.uuid)
        Ai::Teaching.feedback(attempt: attempt)
        assert_equal 2, requests.size
        assert_equal %w[gpt-6-luna gpt-6-luna], requests.map { |request| request[:model] }
        requests.each { |request| assert_includes request[:instructions], "Course language: #{language}." }
        requests.clear
      end
    end
  end
end
