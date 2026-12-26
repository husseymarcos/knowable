require "test_helper"

class Summary::DocumentTest < ActiveSupport::TestCase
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

  private
    def block_for(kind, attributes = {})
      Summary::Document::Block.new({ "kind" => kind }.merge(attributes))
    end
end
