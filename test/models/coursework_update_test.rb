require "test_helper"

class CourseworkUpdateTest < ActiveSupport::TestCase
  test "generation skips building the combined text when the bound proves it fits" do
    course = courses(:physics)
    subset = ready_material(course, "subset.txt", "Subset notes")
    retained = ready_material(course, "retained.txt", "Retained notes")
    update = update_for(course, subset, retained)

    queries = capture_queries { generate!(update) }

    assert update.reload.ready?
    assert_includes update.source_notes, "Subset notes"
    assert_not_includes update.source_notes, "Retained notes"
    assert_equal 1, content_plucks(queries).size
    assert queries.any? { |sql| sql.include?("SUM(LENGTH(") }
  end

  test "combined coursework exactly at the input budget still generates without the exact build" do
    course = courses(:physics)
    subset = ready_material(course, "subset.txt", "Subset notes")
    retained = ready_material(course, "retained.txt", "Retained notes")
    size_combined_to(course, subset, retained, Summary::MAX_SOURCE_LENGTH)
    update = update_for(course, subset, retained)

    queries = capture_queries { generate!(update) }

    assert update.reload.ready?
    assert_equal 1, content_plucks(queries).size
  end

  test "combined coursework one character over the input budget is rejected after the exact build" do
    course = courses(:physics)
    subset = ready_material(course, "subset.txt", "Subset notes")
    retained = ready_material(course, "retained.txt", "Retained notes")
    size_combined_to(course, subset, retained, Summary::MAX_SOURCE_LENGTH + 1)
    update = update_for(course, subset, retained)

    queries = capture_queries do
      error = assert_raises(Generatable::UserError) { generate!(update) }
      assert_equal "Choose fewer materials for this update.", error.message
    end

    assert update.reload.error?
    assert_equal "Choose fewer materials for this update.", update.error_message
    assert_equal 2, content_plucks(queries).size
  end

  private
    def ready_material(course, filename, content)
      material = course.materials.new(status: :ready)
      material.file.attach(io: StringIO.new(content), filename: filename, content_type: "text/plain")
      material.save!(validate: false)
      material.material_chunks.create!(course: course, content: content, position: 0)
      material
    end

    def update_for(course, subset, retained)
      path = course.create_learning_path!(material_ids: [ subset.id, retained.id ])
      path.coursework_updates.create!(material_ids: [ subset.id ], automatic: false)
    end

    # Sizes the retained chunk with multibyte content so the exact combined
    # text notes_for builds is precisely `target` characters long.
    def size_combined_to(course, subset, retained, target)
      subset_length = course.index.notes_for([ subset.id ]).text.length
      chunk = retained.material_chunks.sole
      overhead = course.index.notes_for([ retained.id ]).text.length - chunk.content.length
      chunk.update!(content: "á" * (target - subset_length - Course::Index::PAGE_SEPARATOR.length - overhead))

      assert_equal target, course.index.notes_for([ subset.id, retained.id ]).text.length
    end

    def generate!(update)
      result = { "milestones" => [{ "title" => "New topic", "minutes" => 10 }] }
      Ai::Teaching.stub(:path, result) { update.generate! }
    end

    def capture_queries
      queries = []
      subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |event|
        payload = event.payload
        queries << payload[:sql] unless payload[:name] == "SCHEMA" || payload[:cached]
      end
      yield
      queries
    ensure
      ActiveSupport::Notifications.unsubscribe(subscriber)
    end

    def content_plucks(queries)
      queries.select { |sql| sql.match?(/SELECT[^;]*"material_chunks"\."content"/) && !sql.include?("LENGTH") }
    end
end
