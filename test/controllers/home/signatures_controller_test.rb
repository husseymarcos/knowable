require "test_helper"

class Home::SignaturesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:ada)
    sign_in_as @user
  end

  test "signature is stable while nothing changes" do
    preparing_path

    first = signature
    assert_match(/\A\h{64}\z/, first)
    assert_equal first, signature
  end

  test "signature covers a user with no courses yet" do
    sign_in_as users(:new_student)

    first = signature
    assert_match(/\A\h{64}\z/, first)
    assert_equal first, signature
    assert_equal LearningPath.preparing_signature_for(users(:new_student)), first
  end

  test "signature changes when a path finishes preparing" do
    path = preparing_path
    first = signature

    path.update!(status: :ready)

    assert_not_equal first, signature
  end

  test "signature changes when a path's updated_at is touched" do
    path = preparing_path
    first = signature

    travel 1.second do
      path.touch
      assert_not_equal first, signature
    end
  end

  test "signature changes when a path crosses the stale threshold, with no writes" do
    freeze_time do
      path = preparing_path
      path.update_column(:updated_at, (Generatable::STALE_AFTER - 30.seconds).ago)
      first = signature

      travel 31.seconds
      assert_not_equal first, signature
    end
  end

  test "signature ignores another student's paths" do
    preparing_path
    first = signature

    other_path = courses(:compilers).create_learning_path!(status: :pending, material_ids: [ materials(:compilers_lecture).id ])
    other_path.update!(status: :ready)

    assert_equal first, signature
  end

  test "signature reads the paths in one query" do
    preparing_path

    assert_queries_match(/FROM "learning_paths"/, count: 1) do
      signature
    end
  end

  test "the rendered baseline matches the endpoint signature" do
    preparing_path

    freeze_time do
      assert_equal StudyDay.new(@user).preparing_signature, signature
    end
  end

  test "the preparing frame is wired with the signature poll and its rendered signature" do
    preparing_path

    get home_path

    assert_response :success
    assert_select "turbo-frame#study-calendar[data-refresh-frame-signature-url-value=?]", home_signature_path
    assert_select "turbo-frame#study-calendar[data-refresh-frame-interval-value='3000']"
    assert_includes response.body, LearningPath.preparing_signature_for(@user)
  end

  private
    def preparing_path(course = courses(:physics))
      course.create_learning_path!(status: :pending, material_ids: [ materials(:physics_notes).id ])
    end

    def signature
      get home_signature_path, as: :json
      assert_response :success
      JSON.parse(response.body).fetch("signature")
    end
end
