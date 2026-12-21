class NormalizeStudyGuideContent < ActiveRecord::Migration[8.1]
  class StudyGuide < ActiveRecord::Base
  end

  def up
    StudyGuide.find_each do |guide|
      content = guide.content.to_h
      changed = false

      content.fetch("sections", []).each do |section|
        next if (section.keys & %w[ paragraphs key_point questions demo visuals ]).empty?

        blocks = Array(section["blocks"])
        paragraphs = Array(section.delete("paragraphs"))
        questions = Array(section.delete("questions"))
        key_point = section.delete("key_point")
        blocks << { "kind" => "prose", "title" => nil, "body" => paragraphs, "entries" => [] } if paragraphs.any?
        blocks << { "kind" => "key_points", "title" => nil, "body" => [], "entries" => [ { "label" => "Key point", "detail" => key_point } ] } if key_point.present?
        blocks << { "kind" => "questions", "title" => nil, "body" => [], "entries" => questions.map { |question| { "label" => question["question"], "detail" => question["answer"] } } } if questions.any?
        section.delete("demo")
        section.delete("visuals")
        section["blocks"] = blocks
        changed = true
      end

      guide.update_columns(content: content) if changed
    end
  end

  def down
  end
end
