require "test_helper"

class Summary::DocumentTest < ActiveSupport::TestCase
  test "wraps missing content safely" do
    doc = Summary::Document.new(nil)
    assert_empty doc.sections
    assert_empty doc.sources
    assert_nil doc.preview
    assert_equal 1, doc.reading_minutes
  end

  test "parses sections, blocks, and entries" do
    content = {
      "sections" => [
        {
          "heading" => "Fundamentals",
          "blocks" => [
            {
              "kind" => "prose",
              "title" => "Introduction",
              "body" => [ "First sentence of the summary." ]
            },
            {
              "kind" => "key_points",
              "body" => [ "Core rules:" ],
              "entries" => []
            }
          ]
        }
      ],
      "sources" => [ "physics.pdf" ]
    }

    doc = Summary::Document.new(content)
    assert_equal 1, doc.sections.size
    assert_equal "Fundamentals", doc.sections.first.heading
    assert_equal 2, doc.sections.first.blocks.size
    assert_equal [ "physics.pdf" ], doc.sources
    assert_equal "First sentence of the summary.", doc.preview
    assert_equal 1, doc.reading_minutes

    key_points_block = doc.sections.first.blocks.second
    assert_equal "Core rules:", key_points_block.key_points.lead
  end

  test "sequence entries normalizes numbering" do
    block = Summary::Document::Block.new({
      "kind" => "steps",
      "entries" => [
        { "label" => "1. First step", "detail" => "Do this first" },
        { "label" => "2) Second step", "detail" => "Do this second" }
      ]
    })

    entries = block.sequence.entries
    assert_equal 1, entries.first[:index]
    assert_equal "First step", entries.first[:label]
    assert_equal 2, entries.second[:index]
    assert_equal "Second step", entries.second[:label]
  end

  test "every kind names a partial that exists, so a new kind cannot 500 at render" do
    Summary::Document::Block::KINDS.each do |kind, options|
      partial = Rails.root.join("app/views/summaries/blocks/_#{options.fetch(:partial)}.html.erb")
      assert partial.exist?, "#{kind} points at a missing partial: #{options.fetch(:partial)}"
    end
  end

  test "unknown and missing kinds fall back to prose without a variant" do
    [{ "kind" => "hologram" }, {}].each do |attributes|
      block = Summary::Document::Block.new(attributes)
      assert_equal "prose", block.kind
      assert_equal "prose", block.partial
      assert_nil block.css_class
    end
  end

  test "visuals reject invalid measurements and unknown concept connections" do
    block = block_for("line_chart", "entries" => [
      { "label" => "A", "detail" => "10", "note" => "First observation" },
      { "label" => "B", "detail" => "20" },
      { "label" => "Bad", "detail" => "Infinity" },
      { "label" => "Negative", "detail" => "-5" },
      { "label" => "Missing", "detail" => "unknown" }
    ])
    assert_equal [10.0, 20.0], block.chart.entries.pluck(:value)
    assert_equal [[30.0, 110.0], [570.0, 30.0]], block.chart.points
    assert_equal "First observation", block.chart.entries.first[:note]
    map = block_for("concept_map", "entries" => [
      { "label" => "A", "detail" => "First", "cells" => ["B", "A", "B", "Unknown"] },
      { "label" => "B", "detail" => "Second" }
    ])
    assert_equal ["B"], map.concept_map.links_for(map.entries.first)
    assert_equal [], map.concept_map.links_for(map.entries.last)
  end

  test "reading time counts cells and notes without counting fallback detail twice" do
    document = Summary::Document.new("sections" => [{ "blocks" => [{
      "kind" => "concept_map", "entries" => [
        { "label" => "", "detail" => "word " * 200 },
        { "label" => "", "cells" => ["word " * 200], "note" => "word " * 200 }
      ]
    }] }])

    assert_equal 600, document.sections.first.blocks.first.word_count
    assert_equal 3, document.reading_minutes
  end

  test "reading time excludes hidden table and comparison details" do
    %w[table comparison].each do |kind|
      block = block_for(kind, "entries" => [
        { "label" => "Dimension", "detail" => "hidden " * 200, "cells" => ["word " * 200], "note" => "hidden " * 200 }
      ])

      assert_equal 201, block.word_count
    end
  end

  private
    def block_for(kind, attributes = {})
      Summary::Document::Block.new({ "kind" => kind }.merge(attributes))
    end
end
