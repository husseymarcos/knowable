require "test_helper"

class SummaryTest < ActiveSupport::TestCase
  test "generates HTML study notes from selected coursework" do
    summary = courses(:physics).summaries.create!(source_material_ids: [ materials(:physics_notes).id ])

    stub_ai_summary { summary.generate! }

    assert summary.ready?
    assert_equal "Newton's laws", summary.title
    assert_equal "Motion", summary.sections.first.heading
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
    failure = Faraday::ConnectionFailed.new("SQLite3::SQLException: no such table: private_internal")
    adapter = Object.new
    adapter.define_singleton_method(:chat) { |**| raise failure }
    reported = []

    Rails.error.stub(:report, ->(error, **) { reported << error }) do
      Ai::Client.with_adapter(adapter) do
        assert_raises(Faraday::ConnectionFailed) { summary.generate! }
      end
    end

    assert summary.reload.error?
    assert_equal Generatable::GENERIC_ERROR_MESSAGE, summary.error_message
    assert_includes reported, failure
    assert_not_includes summary.error_message, "SQLite3"
  end

  test "requires a topic when no processed coursework exists" do
    summary = courses(:compilers).summaries.new

    assert_not summary.valid?
    assert_includes summary.errors.full_messages, "Add a topic or processed coursework"
  end

  test "generates from a topic without including unselected coursework" do
    summary = courses(:physics).summaries.create!(extra_request: "Special relativity")

    stub_ai_summary { summary.generate! }

    notes = summary.document.html
    assert_includes notes, "Special relativity"
    assert_not_includes notes, "Newton's laws"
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

  test "visual summaries render accessible controls and preserve expanded content in PDF" do
    summary = summaries(:physics_summary)
    summary.content = { "sections" => [{ "heading" => "Connections", "blocks" => [
      { "kind" => "concept_map", "title" => "Motion", "body" => ["Force changes motion"], "entries" => [
        { "label" => "Force", "detail" => "A push or pull", "cells" => ["Mass"], "note" => "Mass resists acceleration" },
        { "label" => "Mass", "detail" => "Inertia", "cells" => ["Force"] }
      ] },
      { "kind" => "line_chart", "title" => "Speed in m/s", "body" => ["Equal time intervals"], "entries" => [
        { "label" => "Start", "detail" => "0", "note" => "Initially at rest" },
        { "label" => "End", "detail" => "2", "note" => "Final observation" }
      ] }
    ] }], "sources" => [] }
    html = PrintDocument.html(summary)
    assert_includes html, 'class="summary-map-nodes"'
    document = Nokogiri::HTML(html)
    assert_empty document.css(".summary-map-nodes details, .summary-chart-values details")
    assert_includes document.at_css(".summary-map-nodes").text, "Mass resists acceleration"
    assert_includes document.at_css(".summary-chart-values").text, "Final observation"
    assert_includes html, 'role="img"'
    assert_includes html, 'aria-label="Start"'
    assert_includes html, 'points="30.0,190.0 570.0,30.0"'
    pdf = PDF::Reader.new(StringIO.new(PrintDocument.pdf(summary)))
    text = pdf.pages.map(&:text).join.delete(" \n")
    assert_includes text, "Apushorpull"
    assert_includes text, "Massresistsacceleration"
    assert_includes text, "Initiallyatrest"
    assert_includes text, "Finalobservation"
  end

  test "every legacy block kind remains readable in HTML and PDF" do
    summary = summaries(:physics_summary)
    kinds = %w[prose highlight key_points steps timeline flow comparison table code callout bar_chart line_chart concept_map example misconception questions]
    blocks = kinds.map do |kind|
      {
        "kind" => kind, "title" => "#{kind} title", "body" => ["#{kind} explanation"],
        "actors" => ["Reader", "System"], "columns" => ["Item", "Meaning"],
        "entries" => [{ "label" => "#{kind} label", "detail" => "12", "cells" => ["#{kind} cell"], "note" => "#{kind} note" }]
      }
    end
    summary.content = { "sections" => [{ "heading" => "Legacy content", "blocks" => blocks }], "sources" => ["legacy.pdf, page 1"] }
    html = PrintDocument.html(summary)
    document = Nokogiri::HTML(html)
    assert_equal 16, document.css(".summary-block").length
    { "callout" => "summary-insight", "example" => "summary-example", "misconception" => "summary-misconception" }.each do |kind, css_class|
      assert_equal "#{kind} title", document.at_css(".#{css_class} h3").text
    end
    assert_equal 3, document.css(".summary-insight, .summary-example, .summary-misconception").size
    assert_equal ["steps title", "timeline title"], document.css(".summary-sequence h3").map(&:text)
    assert_equal 1, document.css("details").length
    assert document.at_css("details").ancestors.any? { |node| node["class"].to_s.include?("summary-checks") }
    pdf_text = PDF::Reader.new(StringIO.new(PrintDocument.pdf(summary))).pages.map(&:text).join.delete(" \n")
    kinds.each do |kind|
      marker = %w[prose highlight code callout example misconception].include?(kind) ? "#{kind} explanation" : "#{kind} label"
      assert_includes document.text, marker
      if kind == "questions"
        assert_not_includes pdf_text, marker.delete(" ")
      else
        assert_includes pdf_text, marker.delete(" ")
      end
    end
    assert_includes pdf_text, "legacy.pdf,page1"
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
    text = PDF::Reader.new(StringIO.new(PrintDocument.pdf(summary))).pages.map(&:text).join.delete(" \n")
    assert_includes text, "Aceleración"
    assert_includes text, "Laaceleracióncambialavelocidad."
    assert_includes Nokogiri::HTML5(html).at_css("sup").text, "2"
    assert_match(/(?:2E=mc|E=mc2)/, text)
    assert_includes text, "Newton"
    assert_includes text, "lecture.pdf,página3"
  end

  private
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
