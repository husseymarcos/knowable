# The declarative widget vocabulary a lesson may contain. Lessons are sanitized
# HTML, so interactivity lives in these data attributes and is hydrated by
# lesson_widget_controller; every widget also reads as plain markup without JS.
class Lesson
  module Widgets
    TYPES = %w[key judge sort steps predict meter match check].freeze

    # Allowed inside lesson documents in addition to StudyDocument's allowlist.
    ATTRIBUTES = %w[
      type role tabindex aria-label aria-valuemin aria-valuemax aria-valuenow
      data-widget data-widget-label data-head data-score data-question data-mask data-key data-after data-correct-label data-incorrect-label
      data-deck data-card data-answer data-why data-actions data-vote data-feedback
      data-pool data-buckets data-bucket data-item data-bucket-items
      data-chat data-message data-from data-typing data-reply data-hot data-notes data-note data-play data-last
      data-options data-option data-correct data-pct data-reveal data-verdict
      data-confidence data-confidence-slider data-confidence-fill data-confidence-label
      data-gauges data-gauge data-dial data-needle data-tasks data-task data-meter-note
      data-match data-lefts data-rights data-left data-right data-streak
    ].freeze

    # Strip unknown or incomplete widgets and mark the rest for hydration.
    def self.filter(fragment)
      fragment.css("[data-widget]").each do |node|
        type = node["data-widget"].to_s
        if TYPES.include?(type) && valid?(node, type)
          node["data-controller"] = "lesson-widget"
        else
          # Unwrap invalid widgets so their prose still reads in the lesson.
          node.children.to_a.each { |child| node.add_previous_sibling(child) }
          node.remove
        end
      end
    end

    def self.valid?(node, type)
      case type
      when "key" then node.at_css("[data-mask]").present?
      when "judge"
        cards = node.css("[data-card]")
        cards.any? && cards.all? { |card| %w[yes no].include?(card["data-answer"]) } &&
          node.at_css("[data-vote='yes']") && node.at_css("[data-vote='no']")
      when "sort"
        items = node.css("[data-item]").map { |item| item["data-item"].to_s }
        buckets = node.css("[data-bucket]").map { |bucket| bucket["data-bucket"].to_s }
        items.any? && items.all? { |value| buckets.include?(value) }
      when "steps"
        node.at_css("[data-hot]").present? && node.at_css("[data-note]").present?
      when "predict", "check"
        options = node.css("[data-option]")
        options.size >= 2 && options.count { |option| option["data-correct"] == "true" } == 1
      when "meter"
        tasks = node.css("[data-task]")
        gauges = node.css("[data-gauge]").map { |gauge| gauge["data-gauge"].to_s }
        tasks.any? && gauges.include?("capability") && gauges.include?("understanding")
      when "match"
        lefts = node.css("[data-left]").map { |side| side["data-left"].to_s }
        rights = node.css("[data-right]").map { |side| side["data-right"].to_s }
        lefts.any? && lefts.sort == rights.sort
      end
    end
    private_class_method :valid?
  end
end
