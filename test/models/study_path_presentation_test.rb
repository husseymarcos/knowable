require "test_helper"

class StudyPathPresentationTest < ActiveSupport::TestCase
  test "visual maps keep AI styles and SVG isolated from the application" do
    html = '<article><style>svg { width: 100% } .stage { fill: gold }</style><h1>Forces to motion</h1><svg viewBox="0 0 400 200" role="img" aria-label="Course sequence"><g data-session-position="0"><rect class="stage" width="100" height="50"/><text>Forces</text></g><g data-session-position="1"><text>Motion</text></g><foreignObject><iframe src="https://example.com"></iframe></foreignObject></svg><form action="/courses"><button>Submit</button></form><script>alert(1)</script><p onclick="alert(1)">Course</p></article>'
    document = LearningPath::HtmlDocument.new(html, positions: [0, 1])
    assert_equal "0 0 400 200", document.fragment.at_css("svg")["viewBox"]
    assert_includes document.html, ".stage { fill: gold }"
    assert_empty document.fragment.css("script, iframe, foreignObject, form, button, [onclick], [href], [src]")
    assert_includes document.srcdoc, "default-src 'none'"
    assert_includes document.srcdoc, "form-action 'none'"
    assert_includes document.srcdoc, "max-width: none !important"
    assert_includes document.srcdoc, "--background: #f4f4f5"
  end

  test "presentation loads the supplied visualization skill and course context" do
    requests = []
    adapter = Class.new(Ai::Client::FakeAdapter) do
      define_method(:chat) { |**args| requests << args; super(**args) }
    end.new
    Ai::Client.with_adapter(adapter) do
      Ai::Teaching.presentation(milestones: [{ "title" => "Forces", "reason" => "Course source context", "sources" => ["notes.txt"] }], topic: "Physics", language: "en")
    end
    request = requests.sole
    assert_includes request[:instructions], File.read(Rails.root.join("config/skills/visualize/SKILL.md"))
    assert_includes request[:instructions], File.read(Rails.root.join("config/skills/visualize/KNOWABLE.md"))
    assert_includes request[:prompt], "Course source context"
    assert_includes request[:prompt], "not empty placeholders"
    assert_includes request[:prompt], LearningPath::HtmlDocument::PALETTE.to_json
    assert_not_includes request[:instructions], File.read(Rails.root.join("config/skills/teach/SKILL.md"))
  end

  test "generated maps preserve real lessons and strip executable markup" do
    html = '<article><h1>Path</h1><p>A course map.</p><section><h2>Foundations</h2><ol><li><div data-session-position="0"></div></li><li><div data-session-position="1"></div></li></ol><script>alert(1)</script><a href="https://example.com">External</a></section></article>'
    document = LearningPath::HtmlDocument.new(html, positions: [0, 1])
    assert_equal %w[0 1], document.fragment.css("[data-session-position]").map { |slot| slot["data-session-position"] }
    assert_empty document.fragment.css("script, a, [href]")
    assert_raises(StudyDocument::InvalidContent) { LearningPath::HtmlDocument.new(html.sub('position="1"', 'position="0"'), positions: [0, 1]) }
    assert_raises(StudyDocument::InvalidContent) { LearningPath::HtmlDocument.new(html.sub('position="0"', 'position="2"'), positions: [0, 1]) }
  end

  test "path and map requests use Luna and outdated maps cannot overwrite coursework updates" do
    path = courses(:physics).create_learning_path!(material_ids: [materials(:physics_notes).id])
    assert_enqueued_with(job: GenerateStudyPathPresentationJob) { path.generate! }
    path.presentation.generate!
    assert path.reload.presentation_html.present?
    assert_equal ["0", "1"], LearningPath::HtmlDocument.new(path.presentation_html, positions: [0, 1]).fragment.css("[data-session-position]").map { |slot| slot["data-session-position"] }
    path.update!(presentation_html: nil)
    captured = []
    adapter = Class.new(Ai::Client::FakeAdapter) do
      attr_accessor :captured, :on_presentation
      def chat(**args)
        captured << args.fetch(:model)
        on_presentation&.call if args[:instructions].start_with?("TEACH_PRESENTATION")
        super
      end
    end.new
    adapter.captured = captured
    adapter.on_presentation = -> { LearningPath.find(path.id).update!(milestones: path.milestones + [{ "title" => "New coursework", "minutes" => 15 }]) }
    Ai::Client.with_adapter(adapter) do
      Ai::Teaching.path(notes: "Forces", topic: "Physics")
      path.presentation.generate!
    end
    assert_nil path.reload.presentation_html
    assert_equal ["gpt-6-luna", "gpt-6-luna"], captured
  end
end
