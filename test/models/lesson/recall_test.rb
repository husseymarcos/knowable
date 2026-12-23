require "test_helper"

class Lesson::RecallTest < ActiveSupport::TestCase
  JARGON = '<aside class="lesson-callout lesson-callout--jargon"><p><strong>%s:</strong> %s</p></aside>'

  test "ideas are the terms a lesson defines in plain words, with the part that explains each" do
    document = Lesson::HtmlDocument.new(article(
      "<section><h2>One</h2><p><strong>Bold</strong> text is no definition.</p></section>",
      "<section><h2>Two</h2>#{format(JARGON, "Net force", "all the pushes added up.")}<aside class=\"lesson-callout lesson-callout--jargon\"><p>No term here.</p></aside></section>"
    ))

    assert_equal [ [ "Net force", "All the pushes added up.", 1 ] ], document.ideas.map { |idea| [ idea.term, idea.meaning, idea.section ] }
  end

  test "Nova recalls this lesson's terms and those of finished lessons in the same course" do
    finished = lesson_with("Net force", completed_at: Time.current)
    lesson_with("Unread term")
    lesson_with("Other course", course: users(:ada).courses.create!(name: "History"), completed_at: Time.current)
    current = lesson_with("Torque")

    assert_equal [ [ "Torque", current.id ], [ "Net force", finished.id ] ], current.recall_ideas.map { |idea| idea.values_at(:term, :lesson_id) }
    assert_equal "One", current.recall_ideas.first[:source]
  end

  test "a problem belongs to the part it names, or to the set at the end" do
    sections = [ 1, "2", nil, 0, "x" ].map { |part| task({ "question" => "?", "answer" => "!", "part" => part }.compact).section }
    assert_equal [ 0, 1, nil, nil, nil ], sections
  end

  test "two misses in a row mean stuck; a correct answer clears it" do
    miss, hit = [ "needs_practice", "correct" ].map { |outcome| Attempt.new(status: "ready", outcome: outcome) }
    exercise = { "question" => "?", "answer" => "!" }

    assert_not task(exercise, [ miss ]).stuck?
    assert task(exercise, [ hit, miss, miss ]).stuck?
    assert_not task(exercise, [ miss, miss, hit ]).stuck?
  end

  private
    def article(*sections) = "<article><h1>Lesson</h1>#{sections.join}</article>"

    def lesson_with(term, course: courses(:physics), completed_at: nil)
      create_ready_lesson(course, topic: "About #{term}", html: article("<section><h2>One</h2>#{format(JARGON, term, "what it means.")}</section>"))
        .tap { |lesson| lesson.study_session.update!(completed_at: completed_at) if completed_at }
    end

    def task(exercise, attempts = [])
      Lesson::Practice::Task.new(index: 0, exercise: exercise, attempts: attempts, revealed: false, active: false)
    end
end
