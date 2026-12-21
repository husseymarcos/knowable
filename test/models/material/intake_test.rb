require "test_helper"

class Material::IntakeTest < ActiveSupport::TestCase
  test "a valid batch creates one material per file and accepts" do
    course = courses(:compilers)

    result = Material::Intake.for(course).submit(uploads("a.txt", "b.txt"))

    assert result.accepted?
    assert_equal :ok, result.outcome
    assert_equal [ "a.txt", "b.txt" ], result.materials.map(&:filename)
    assert_empty result.rejected
    assert_nil result.message
  end

  test "an empty batch is accepted and creates nothing" do
    course = courses(:compilers)

    result = assert_no_difference -> { course.materials.count } do
      Material::Intake.for(course).submit([])
    end

    assert result.accepted?
    assert result.empty?
    assert_equal :empty, result.outcome
  end

  test "a batch beyond the remaining allowance is refused whole" do
    course = courses(:compilers)
    material_limit.times { |index| create_material(course, filename: "file#{index}.txt") }

    result = assert_no_difference -> { course.materials.count } do
      Material::Intake.for(course).submit(uploads("extra.txt"))
    end

    assert_not result.accepted?
    assert_equal :course_full, result.outcome
  end

  test "one unsupported file refuses the whole batch and names it" do
    course = courses(:compilers)

    result = assert_no_difference -> { course.materials.count } do
      Material::Intake.for(course).submit([ upload("notes.txt", "text/plain"), upload("photo.png", "image/png") ])
    end

    assert_not result.accepted?
    assert_equal :rejected, result.outcome
    assert_equal [ "photo.png" ], result.rejected.map { |rejection| rejection[:filename] }
    assert_equal [ :unsupported_type ], result.rejected.map { |rejection| rejection[:reason] }
    assert_includes result.message, "photo.png"
    assert_includes result.message, "PDF, DOCX, PPTX, Markdown, or text file"
  end

  test "refusing a batch reads the course's room without locking it" do
    course = courses(:compilers)
    queries = []
    subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*args|
      queries << ActiveSupport::Notifications::Event.new(*args).payload[:sql]
    end

    result = Material::Intake.for(course).submit([ upload("notes.txt", "text/plain"), upload("photo.png", "image/png") ])

    assert_equal :rejected, result.outcome
    assert_empty queries.grep(/\A(?:BEGIN|COMMIT)/)
    assert_empty queries.grep(/FROM "courses" WHERE "courses"\."id"/)
    # A small course only needs its count; below the smallest allowance the plan cannot matter.
    assert queries.any? { |sql| sql.match?(/FROM "materials" WHERE "materials"\."course_id"/) }
    assert_empty queries.grep(/pay_subscriptions/)
    assert_equal Material::Intake.for(course).remaining_slots, result.remaining_slots
  ensure
    ActiveSupport::Notifications.unsubscribe(subscriber) if subscriber
  end

  test "a full course's refusal outranks an unsupported file" do
    course = courses(:compilers) # one fixture material
    material_limit.times { |index| create_material(course, filename: "file#{index}.txt") }

    result = Material::Intake.for(course).submit([ upload("photo.png", "image/png") ])

    assert_equal :course_full, result.outcome
    assert_equal "This course has reached its file limit.", result.message
  end

  test "a pro course with room still refuses an unsupported file" do
    course = courses(:compilers) # one fixture material
    upgrade_user(course.user)
    10.times { |index| create_material(course, filename: "file#{index}.txt") }

    result = Material::Intake.for(course).submit([ upload("photo.png", "image/png") ])

    assert_equal :rejected, result.outcome
    assert_equal [ "photo.png" ], result.rejected.map { |rejection| rejection[:filename] }
  end

  test "an empty batch neither locks the course nor reads its room" do
    course = courses(:compilers)
    queries = []
    subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*args|
      queries << ActiveSupport::Notifications::Event.new(*args).payload[:sql]
    end

    result = Material::Intake.for(course).submit([])

    assert result.empty?
    assert_empty queries.grep(/\A(?:BEGIN|COMMIT)/)
    assert_empty queries.grep(/pay_subscriptions|FROM "materials" WHERE "materials"\."course_id"|FROM "courses"/)
    # The room is measured on first read, and still agrees with intake.
    assert_equal Material::Intake.for(course).remaining_slots, result.remaining_slots
  ensure
    ActiveSupport::Notifications.unsubscribe(subscriber) if subscriber
  end

  test "an oversized file is refused by reason and message" do
    course = courses(:compilers)
    big = upload("huge.txt", "text/plain", size: Material::Intake::MAX_SIZE + 1)

    result = Material::Intake.for(course).submit([ big ])

    assert_equal :rejected, result.outcome
    assert_equal [ :too_large ], result.rejected.map { |rejection| rejection[:reason] }
    assert_includes result.message, "smaller than"
  end

  test "a file exactly at the size limit is accepted" do
    course = courses(:compilers)
    exact = upload("edge.txt", "text/plain", size: Material::Intake::MAX_SIZE)

    result = Material::Intake.for(course).submit([ exact ])

    assert result.accepted?
  end

  test "a PowerPoint sent as application/zip is accepted, as the server rule allows" do
    course = courses(:compilers)

    result = Material::Intake.for(course).submit([ upload("lecture.pptx", "application/zip") ])

    assert result.accepted?
  end

  test "a zip that is not named .pptx is refused" do
    course = courses(:compilers)

    result = Material::Intake.for(course).submit([ upload("archive.zip", "application/zip") ])

    assert_equal :rejected, result.outcome
  end

  test "a course with room says how much room it has" do
    course = courses(:compilers) # one fixture material
    # Fill the course down to exactly three free slots, then send four.
    (material_limit - 4).times { |index| create_material(course, filename: "file#{index}.txt") }
    assert_equal 3, Material::Intake.for(course).remaining_slots

    result = Material::Intake.for(course).submit(uploads("a.txt", "b.txt", "c.txt", "d.txt"))

    assert_equal :course_full, result.outcome
    # The room is measured as the batch arrives, so the student is told the room that was there,
    # not the room this batch just used up.
    assert_equal "Choose up to 3 files per course.", result.message
  end

  test "the payload key names are what the file picker reads" do
    controller = Rails.root.join("app/javascript/controllers/course_file_picker_controller.js").read
    rule_keys = Material::Intake.picker_payload(courses(:compilers)).keys.map(&:to_s)

    assert_match "static values = { rule: Object }", controller
    rule_keys.each { |key| assert_includes controller, "ruleValue.#{key}" }
  end

  private
    def material_limit(tier = :free)
      Plan.new(tier:).limit_for(:materials)
    end

    def uploads(*names)
      names.map { |name| upload(name, "text/plain") }
    end

    def upload(name, type, size: 64)
      Rack::Test::UploadedFile.new(StringIO.new("x" * size), type, true, original_filename: name)
    end
end
