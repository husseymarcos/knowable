require "test_helper"

class Courses::MaterialsSignaturesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:ada)
    @course = courses(:physics)
    @path = @course.learning_path || @course.create_learning_path!(status: :pending)
    sign_in_as @user
  end

  test "signature is stable while nothing changes" do
    create_material(@course, status: :processing)

    first = signature

    assert_match(/\A\h{64}\z/, first)
    assert_equal first, signature
  end

  test "signature changes when a material finishes preparing" do
    material = create_material(@course, status: :processing)
    first = signature

    material.update!(status: :ready)

    assert_not_equal first, signature
  end

  test "signature changes when a material's updated_at is touched" do
    material = create_material(@course, status: :processing)
    first = signature

    travel 1.second do
      material.touch
      assert_not_equal first, signature
    end
  end

  # The sibling file is already ready and its row never changes: publishing
  # a path that cites it grows its lesson count, so its tile flips from
  # "No lessons yet" to a count with no material write.
  test "signature changes when a published session starts citing an already-ready file, with no material row change" do
    ready = create_material(@course, filename: "notes.txt", status: :ready)
    create_material(@course, filename: "other.txt", status: :processing)
    first = signature
    ready_before = ready.reload.attributes

    @path.update!(milestones: [ { "title" => "Cells", "minutes" => 15, "sources" => [ "notes" ] } ])
    @path.study_sessions.create!(topic: "Cells", position: 0, minutes: 15)

    assert_equal ready_before, ready.reload.attributes
    assert_equal 1, Course::Overview.new(@course.reload, user: @user).lessons_from(ready).size
    assert_not_equal first, signature
  end

  test "signature rolls when today crosses a week-group boundary, with no writes" do
    material = create_material(@course, status: :processing)

    base = Time.current
    first = nil
    travel_to base do
      material.update_column(:created_at, 6.days.ago)
      first = signature
    end

    travel_to(base + 2.days) do
      assert_not_equal first, signature
    end
  end

  test "signature matches the overview baseline rendered in the view" do
    ready = create_material(@course, filename: "notes.txt", status: :ready)
    create_material(@course, filename: "other.txt", status: :processing)
    @path.update!(milestones: [ { "title" => "Cells", "minutes" => 15, "sources" => [ "notes" ] } ])
    @path.study_sessions.create!(topic: "Cells", position: 0, minutes: 15)

    assert_equal 1, Course::Overview.new(@course.reload, user: @user).lessons_from(ready).size
    assert_equal Course::Overview.new(@course.reload, user: @user).materials_signature, signature
  end

  test "signature reads the materials and the path with folded session positions in two queries" do
    create_material(@course, status: :processing)

    assert_queries_match(/FROM "(courses|materials|learning_paths)"/, count: 2) { signature }
    # The course lookup is folded into the materials pluck as the FROM
    # table, so no query reads courses on its own.
    assert_queries_match(/FROM "courses" WHERE/, count: 0) { signature }
  end

  test "signature matches the overview baseline for a course with no materials" do
    course = @user.courses.create!(name: "Empty")

    assert_equal Course::Overview.new(course.reload, user: @user).materials_signature, signature(course)
  end

  test "signature matches the overview baseline with several sessions citing one file" do
    ready = create_material(@course, filename: "notes.txt", status: :ready)
    create_material(@course, filename: "other.txt", status: :processing)
    @path.update!(milestones: [
      { "title" => "Cells", "minutes" => 15, "sources" => [ "notes" ] },
      { "title" => "Plants", "minutes" => 15, "sources" => [ "notes" ] }
    ])
    @path.study_sessions.create!(topic: "Cells", position: 0, minutes: 15)
    @path.study_sessions.create!(topic: "Plants", position: 1, minutes: 15)

    assert_equal 2, Course::Overview.new(@course.reload, user: @user).lessons_from(ready).size
    assert_equal Course::Overview.new(@course.reload, user: @user).materials_signature, signature
    assert_equal signature, signature
  end

  test "the preparing materials frame is wired with the signature poll and its rendered signature" do
    course = @user.courses.create!(name: "Biology")
    create_material(course, status: :processing)
    assert_predicate Course::Overview.new(course, user: @user), :plan_preparing?

    get course_path(course)

    assert_response :success
    assert_select "turbo-frame[data-refresh-frame-signature-url-value=?]", course_materials_signature_path(course)
    assert_includes response.body, Course::Overview.new(course.reload, user: @user).materials_signature
  end

  test "another user's course is a 404" do
    get course_materials_signature_path(courses(:compilers)), as: :json

    assert_response :not_found
  end

  test "a missing course is a 404" do
    get course_materials_signature_path(999_999), as: :json

    assert_response :not_found
  end

  private
    def signature(course = @course)
      get course_materials_signature_path(course), as: :json
      assert_response :success
      JSON.parse(response.body).fetch("signature")
    end
end
