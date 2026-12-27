require "test_helper"

class CodeHighlighterTest < ActiveSupport::TestCase
  test "keywords, declared names, strings, numbers, and comments get token spans" do
    html = CodeHighlighter.highlight(<<~'CODE', "ruby")
      class Formatter
        def greet
          "hi" # welcome
          42
        end
      end
    CODE

    assert_includes html, %(<span class="kd">class</span>)
    assert_includes html, %(<span class="nc">Formatter</span>)
    assert_includes html, %(<span class="kd">def</span>)
    assert_includes html, %(<span class="nf">greet</span>)
    assert_includes html, %(<span class="s">&quot;hi&quot;</span>)
    assert_includes html, %(<span class="cm"># welcome</span>)
    assert_includes html, %(<span class="mi">42</span>)
  end

  test "language aliases resolve to their keyword tables" do
    assert_includes CodeHighlighter.highlight("def f", "py"), %(<span class="kd">def</span>)
    assert_includes CodeHighlighter.highlight("def f", "rb"), %(<span class="kd">def</span>)
  end

  test "markup tags get name spans" do
    html = CodeHighlighter.highlight("<p>hi</p>", "html")

    assert_equal 2, html.scan(%(<span class="nt">p</span>)).size
    assert_includes html, %(&lt;/<span class="nt">p</span>&gt;)
  end

  test "code contents are escaped inside spans" do
    html = CodeHighlighter.highlight(%q(x = "<b>"), "ruby")

    assert_includes html, %(<span class="s">&quot;&lt;b&gt;&quot;</span>)
    assert_not_includes html, "<b>"
  end

  test "untagged and unknown languages render as escaped plain text" do
    [ nil, "brainfuck" ].each do |language|
      html = CodeHighlighter.highlight("<b>def</b>", language)

      assert_equal "&lt;b&gt;def&lt;/b&gt;", html
      assert_no_match(/<span/, html)
    end
  end
end
