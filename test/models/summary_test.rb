require "test_helper"
require "open3"

class SummaryTest < ActiveSupport::TestCase
  test "generates HTML study notes from selected coursework" do
    summary = courses(:physics).summaries.create!(source_material_ids: [ materials(:physics_notes).id ])

    stub_ai_summary { summary.generate! }

    assert summary.ready?
    assert_equal "Newton's laws", summary.title
    assert_equal "Motion", summary.sections.first.heading
  end

  test "regenerating clears memoized citation references" do
    course = courses(:physics)
    summary = course.summaries.create!(source_material_ids: [ materials(:physics_notes).id ])

    assert_equal [ "notes.txt" ], summary.citation_references.keys

    stub_ai_summary { summary.generate! }

    later = create_material(course, filename: "later.pdf", status: :ready)
    summary.update!(source_material_ids: [])

    assert_equal later, summary.citation_references["later.pdf"]
  end

  test "does not include unselected material" do
    course = courses(:physics)
    unselected = course.materials.new(status: :ready)
    unselected.save!(validate: false)
    unselected.material_chunks.create!(course: course, content: "Unselected material", position: 0)
    summary = course.summaries.create!(source_material_ids: [ materials(:physics_notes).id ])

    stub_ai_summary { summary.generate! }

    notes = summary.document.html
    assert_includes notes, "Newton's laws"
    assert_not_includes notes, "Unselected material"
  end

  test "summarizing all coursework skips material that is not ready" do
    failed = materials(:failed_physics_notes)
    failed.material_chunks.create!(course: failed.course, content: "Unprocessed extraction text", position: 0)
    summary = courses(:physics).summaries.create!

    stub_ai_summary { summary.generate! }

    notes = summary.document.html
    assert_includes notes, "Newton's laws"
    assert_not_includes notes, "Unprocessed extraction text"
  end

  test "extra request accompanies all selected material" do
    material = materials(:physics_notes)
    material.material_chunks.create!(course: material.course, content: "Additional context", position: 1)
    summary = material.course.summaries.create!(extra_request: "Add economic indicators", source_material_ids: [ material.id ])

    stub_ai_summary { summary.generate! }

    notes = summary.document.html
    assert_includes notes, "Add economic indicators"
    assert_includes notes, "Newton's laws"
    assert_includes notes, "Additional context"
  end

  test "supplies multi-page PDF chunks in page order" do
    material = materials(:physics_notes)
    material.material_chunks.create!(course: material.course, content: "page one start", position: 0, page: 1)
    material.material_chunks.create!(course: material.course, content: "page one end", position: 1, page: 1)
    material.material_chunks.create!(course: material.course, content: "page two start", position: 0, page: 2)
    summary = material.course.summaries.create!(source_material_ids: [ material.id ])

    stub_ai_summary { summary.generate! }

    notes = summary.document.html
    assert_operator notes.index("page one start"), :<, notes.index("page one end")
    assert_operator notes.index("page one end"), :<, notes.index("page two start")
    assert_operator notes.index("page two start"), :<, notes.index("Newton's laws")
  end

  test "coursework at the input budget still generates" do
    material = materials(:physics_notes)
    material.material_chunks.destroy_all
    header = "Source: #{material.filename}\n"
    material.material_chunks.create!(course: material.course, content: "x" * (Summary::MAX_SOURCE_LENGTH - header.length), position: 0)
    summary = material.course.summaries.create!(source_material_ids: [ material.id ])

    stub_ai_summary { summary.generate! }

    assert summary.reload.ready?
  end

  test "generation fails with guidance when coursework exceeds the input budget" do
    material = materials(:physics_notes)
    material.material_chunks.destroy_all
    header = "Source: #{material.filename}\n"
    material.material_chunks.create!(course: material.course, content: "x" * (Summary::MAX_SOURCE_LENGTH - header.length + 1), position: 0)
    summary = material.course.summaries.create!(source_material_ids: [ material.id ])

    assert_raises(StandardError) { summary.generate! }

    summary.reload
    assert summary.error?
    assert_equal "Selected coursework is too large to summarize. Try selecting fewer materials.", summary.error_message
  end

  test "unexpected generation failures store a friendly message and report the raw error" do
    summary = courses(:physics).summaries.create!(extra_request: "Motion")
    failure = Ai::OpenAi::ConnectionError.new("SQLite3::SQLException: no such table: private_internal")
    adapter = Object.new
    adapter.define_singleton_method(:chat) { |**| raise failure }
    reported = []

    Rails.error.stub(:report, ->(error, **) { reported << error }) do
      Ai::Client.with_adapter(adapter) do
        assert_raises(Ai::OpenAi::ConnectionError) { summary.generate! }
      end
    end

    assert summary.reload.error?
    assert_equal Generatable::GENERIC_ERROR_MESSAGE, summary.error_message
    assert_includes reported, failure
    assert_not_includes summary.error_message, "SQLite3"
  end

  test "generates from a topic without including unselected coursework" do
    summary = courses(:physics).summaries.create!(extra_request: "Special relativity")

    stub_ai_summary { summary.generate! }

    notes = summary.document.html
    assert_includes notes, "Special relativity"
    assert_not_includes notes, "Newton's laws"
  end

  test "preload_card_metadata warms partial records so card_metadata needs no content" do
    store = ActiveSupport::Cache::MemoryStore.new
    partial = Summary.select(:id, :course_id, :title, :status, :updated_at).find(summaries(:physics_summary).id)

    Rails.stub(:cache, store) do
      Summary.preload_card_metadata([ partial ])

      assert_not partial.has_attribute?(:content)
      assert_equal "A summary.", partial.card_metadata[:preview]
      assert_equal 1, partial.card_metadata[:section_count]
      assert_equal 1, partial.card_metadata[:reading_minutes]
    end
  end

  test "preload_card_metadata hits the warmed cache without loading content again" do
    store = ActiveSupport::Cache::MemoryStore.new
    warm = Summary.select(:id, :course_id, :title, :status, :updated_at).find(summaries(:physics_summary).id)

    Rails.stub(:cache, store) do
      Summary.preload_card_metadata([ warm ])
      fresh = Summary.select(:id, :course_id, :title, :status, :updated_at).find(summaries(:physics_summary).id)
      queries = capture_summaries_sql { Summary.preload_card_metadata([ fresh ]) }

      assert_equal "A summary.", fresh.card_metadata[:preview]
      assert_empty queries.select { |sql| sql.match?(/SELECT.*"summaries"\."content"/) }
    end
  end

  test "card_metadata on a partial record without preload loads content instead of crashing" do
    partial = Summary.select(:id, :course_id, :title, :status, :updated_at).find(summaries(:physics_summary).id)

    assert_equal "A summary.", partial.card_metadata[:preview]
  end

  test "ready status can be saved after source material is removed" do
    summary = courses(:physics).summaries.create!
    summary.course.materials.destroy_all

    summary.update!(title: "Motion", status: :ready)

    assert summary.ready?
  end

  test "a stuck summary is retried through the same rule" do
    summary = courses(:physics).summaries.create!(source_material_ids: [ materials(:physics_notes).id ])
    summary.update_column(:updated_at, Generatable::STALE_AFTER.ago - 1.minute)

    assert_enqueued_with(job: GenerateJob, args: [ summary ]) do
      assert summary.retry_later
    end

    assert summary.pending?
  end

  test "a retried summary leaves the earlier run unable to publish" do
    summary = courses(:physics).summaries.create!(source_material_ids: [ materials(:physics_notes).id ])
    adapter = Class.new(Ai::Client::FakeAdapter) do
      define_method(:chat) do |**arguments|
        summary.update_column(:updated_at, Generatable::STALE_AFTER.ago - 1.minute)
        summary.retry_later
        super(**arguments)
      end
    end.new

    Ai::Client.with_adapter(adapter) { summary.generate! }

    assert summary.reload.pending?
    assert_nil summary.title
  end

  test "incomplete generation records an actionable error without publishing content" do
    summary = courses(:physics).summaries.create!(extra_request: "Motion")
    adapter = Ai::Client::FakeAdapter.new(summary_response: "<article><h1>Motion</h1><h2>Force</h2><p>Truncated")

    assert_raises(StudyDocument::InvalidContent) do
      Ai::Client.with_adapter(adapter) { summary.generate! }
    end
    assert summary.reload.error?
    assert_equal({}, summary.content)
    assert_includes summary.error_message, "Try generating again"
  end

  test "HTML notes export accented prose tables equations and sources as PDF" do
    summary = summaries(:physics_summary)
    summary.update!(title: "Aceleración", content: { "html" => "<article><h1>Aceleración</h1><section><h2>Fuerza</h2><p>La aceleración cambia la velocidad.</p><table><caption>Unidades</caption><tr><th>Fuerza</th><td>Newton</td></tr></table><p>E = mc<sup>2</sup></p></section><footer><p>lecture.pdf, página 3</p></footer></article>" })

    html = PrintDocument.html(summary)
    assert_empty Nokogiri::HTML5(html).css(".summary-toolbar, .summary-progress-bar, nav, script, link")
    text, error, status = Open3.capture3("pdftotext", "-enc", "UTF-8", "-", "-", stdin_data: PrintDocument.pdf(summary), binmode: true)
    assert status.success?, error
    text.force_encoding("UTF-8").delete!(" \n")
    assert_includes text, "Aceleración"
    assert_includes text, "Laaceleracióncambialavelocidad."
    assert_includes Nokogiri::HTML5(html).at_css("sup").text, "2"
    assert_includes text.unicode_normalize(:nfkc), "E=mc2"
    assert_includes text, "Newton"
    assert_includes text, "lecture.pdf,página3"
  end

  private
    def capture_summaries_sql
      queries = []
      subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
        queries << payload[:sql] if payload[:sql].match?(/summaries/) && payload[:name] != "SCHEMA"
      end
      yield
      queries
    ensure
      ActiveSupport::Notifications.unsubscribe(subscriber)
    end

    def stub_ai_summary
      adapter = Class.new(Ai::Client::FakeAdapter) do
        def chat(model:, instructions:, prompt:, max_output_tokens: nil, schema: nil)
          notes_match = prompt[/Build the summary from this coursework:\s*(.*?)\s*Requested topic/m, 1]
          extra_match = prompt[/Requested topic or focus:\s*([^\n]*)/, 1]&.strip
          extra_match = nil if extra_match == "Explain the supplied coursework in complete study notes."
          body_text = "#{extra_match}\n#{notes_match}"

          "<article><h1>Newton's laws</h1><section><h2>Motion</h2><p>#{ERB::Util.html_escape(body_text.first(100_000))}</p></section><footer><p>notes.txt</p></footer></article>"
        end
      end.new

      Ai::Client.with_adapter(adapter) do
        yield
      end
    end
end
