require "test_helper"

class LessonSearchTest < ActiveSupport::TestCase
  test "matches lesson titles headings and body text" do
    lesson = create_ready_lesson(topic: "Planetary motion", html: "<article><h1>Kepler</h1><section><h2>Orbital period</h2><p>Ellipses describe the path.</p></section></article>")

    assert_includes lessons_for("Kepler"), lesson
    assert_includes lessons_for("Orbital"), lesson
    assert_includes lessons_for("Ellipses"), lesson
  end

  test "a new current revision replaces the old searchable text" do
    lesson = create_ready_lesson(topic: "Changing lesson", html: html_with("obsolete"))
    replacement = lesson.lesson_revisions.create!(html: html_with("replacement"), exercises: [])
    lesson.update!(current_revision: replacement)

    assert_not_includes lessons_for("obsolete"), lesson
    assert_includes lessons_for("replacement"), lesson
  end

  test "a ready lesson loads no more than the bounded candidates" do
    12.times { |index| create_ready_lesson(topic: "Bounded lesson #{index}", html: html_with("boundedtoken")) }

    parsed = 0
    parse = StudyDocument.method(:read_persisted)
    StudyDocument.stub(:read_persisted, ->(html) { parsed += 1; parse.call(html) }) do
      Rails.stub(:cache, ActiveSupport::Cache::MemoryStore.new) do
        assert_equal CommandSearch::LIMIT, lessons_for("boundedtoken").size
      end
    end

    assert_operator parsed, :<=, CommandSearch::LIMIT
  end

  test "schema dump includes vec0 and fts5 virtual tables" do
    dump = StringIO.new
    ActiveRecord::SchemaDumper.dump(ActiveRecord::Base.connection_pool, dump)

    assert_includes dump.string, 'create_virtual_table "chunk_embeddings", "vec0"'
    assert_includes dump.string, 'create_virtual_table "lesson_searches", "fts5"'
  end

  test "generating a lesson indexes accented headings and body text for search" do
    path = courses(:physics).create_learning_path!(status: :ready, source_notes: "Apuntes de clase.")
    session = path.study_sessions.create!(topic: "Mecánica cuántica", position: 0, minutes: 15)
    lesson = session.create_lesson!(title: session.topic)
    payload = {
      "html" => "<article><h1>Ecuación de Schrödinger</h1><section><h2>Función de onda</h2><p>La partícula cuántica describe probabilidades.</p></section></article>",
      "reference_html" => "<article><h1>Referencia</h1><section><h2>Pasos</h2><p>Normalizar la función.</p></section></article>",
      "exercises" => [ { "question" => "¿Qué describe?", "answer" => "Probabilidades." } ]
    }.to_json
    adapter = Class.new { define_method(:chat) { |**| payload } }.new

    Ai::Client.with_adapter(adapter) { lesson.generate! }

    assert_predicate lesson.reload, :ready?
    assert_includes lessons_for("ecuacion"), lesson
    assert_includes lessons_for("cuantica"), lesson
    assert_includes lessons_for("particula"), lesson
  end

  private
    def lessons_for(query)
      CommandSearch.new(users(:ada), query).lessons.map(&:lesson)
    end

    def html_with(text)
      "<article><h1>#{text}</h1><section><h2>#{text}</h2><p>#{text}</p></section></article>"
    end
end
