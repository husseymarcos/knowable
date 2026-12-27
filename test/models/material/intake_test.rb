require "test_helper"

class Material::IntakeTest < ActiveSupport::TestCase
  test "a valid batch creates one material per file and accepts" do
    course = courses(:compilers)

    result = Material::Intake.new(course).submit(uploads("a.txt", "b.txt"))

    assert result.accepted?
    assert_equal :ok, result.outcome
    assert_equal [ "a.txt", "b.txt" ], result.materials.map(&:filename)
    assert_empty result.rejected
    assert_nil result.message
  end

  test "one unsupported file refuses the whole batch and names it" do
    course = courses(:compilers)

    result = assert_no_difference -> { course.materials.count } do
      Material::Intake.new(course).submit([ upload("notes.txt", "text/plain"), upload("photo.png", "image/png") ])
    end

    assert_not result.accepted?
    assert_equal :rejected, result.outcome
    assert_equal [ "photo.png" ], result.rejected.map { |rejection| rejection[:filename] }
    assert_equal [ :unsupported_type ], result.rejected.map { |rejection| rejection[:reason] }
    assert_includes result.message, "photo.png"
    assert_includes result.message, "PDF, DOCX, PPTX, Markdown, or text file"
  end

  test "a full course's refusal outranks an unsupported file" do
    course = courses(:compilers) # one fixture material
    material_limit.times { |index| create_material(course, filename: "file#{index}.txt") }

    result = Material::Intake.new(course).submit([ upload("photo.png", "image/png") ])

    assert_equal :course_full, result.outcome
    assert_equal "This course has reached its file limit.", result.message
  end

  test "an oversized file is refused by reason and message" do
    course = courses(:compilers)
    big = upload("huge.txt", "text/plain", size: Material::Intake::MAX_SIZE + 1)

    result = Material::Intake.new(course).submit([ big ])

    assert_equal :rejected, result.outcome
    assert_equal [ :too_large ], result.rejected.map { |rejection| rejection[:reason] }
    assert_includes result.message, "smaller than"
  end

  test "a file exactly at the size limit is accepted" do
    course = courses(:compilers)
    exact = upload("edge.txt", "text/plain", size: Material::Intake::MAX_SIZE)

    result = Material::Intake.new(course).submit([ exact ])

    assert result.accepted?
  end

  test "a PowerPoint sent as application/zip is accepted, as the server rule allows" do
    course = courses(:compilers)

    result = Material::Intake.new(course).submit([ upload("lecture.pptx", "application/zip") ])

    assert result.accepted?
  end

  test "a PowerPoint upload enqueues no preview job by default" do
    course = courses(:compilers)

    assert_no_enqueued_jobs only: PrepareMaterialPreviewJob do
      result = Material::Intake.new(course).submit([ upload("lecture.pptx", Material::Intake::PPTX_TYPE) ])
      assert result.accepted?
    end
  end

  test "a PowerPoint upload with preview enqueues the preview job" do
    course = courses(:compilers)

    assert_enqueued_jobs 1, only: PrepareMaterialPreviewJob do
      result = Material::Intake.new(course).submit([ upload("lecture.pptx", Material::Intake::PPTX_TYPE) ], preview: true)
      assert result.accepted?
    end
  end

  test "a zip that is not named .pptx is refused" do
    course = courses(:compilers)

    result = Material::Intake.new(course).submit([ upload("archive.zip", "application/zip") ])

    assert_equal :rejected, result.outcome
  end

  test "a course with room says how much room it has" do
    course = courses(:compilers) # one fixture material
    # Fill the course down to exactly three free slots, then send four.
    (material_limit - 4).times { |index| create_material(course, filename: "file#{index}.txt") }
    assert_equal 3, Material::Intake.new(course).remaining_slots

    result = Material::Intake.new(course).submit(uploads("a.txt", "b.txt", "c.txt", "d.txt"))

    assert_equal :course_full, result.outcome
    # The room is measured as the batch arrives, so the student is told the room that was there,
    # not the room this batch just used up.
    assert_equal "Choose up to 3 files per course.", result.message
  end

  test "picker payload reports the intake remaining by default" do
    course = courses(:compilers) # one fixture material

    assert_equal Material::Intake.new(course).remaining_slots, Material::Intake.picker_payload(course).fetch(:remaining)
  end

  test "picker payload uses a given remaining, including zero, instead of recounting" do
    course = courses(:compilers)

    assert_equal 0, Material::Intake.picker_payload(course, remaining: 0).fetch(:remaining)
    assert_equal 7, Material::Intake.picker_payload(course, remaining: 7).fetch(:remaining)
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
