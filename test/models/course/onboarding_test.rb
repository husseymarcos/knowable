require "test_helper"

class Course::OnboardingTest < ActiveSupport::TestCase
  setup do
    @course = users(:new_student).courses.create!(name: "Mechanics")
  end

  test "display checks loaded materials without queries" do
    freeze_time do
      pending = create_material(@course)
      stale = create_material(@course, status: :processing)
      ready = create_material(@course, status: :ready)
      failed = create_material(@course, status: :error)
      pending.update_column(:updated_at, Generatable::STALE_AFTER.ago)
      [stale, ready].each { |material| material.update_column(:updated_at, Generatable::STALE_AFTER.ago - 1.second) }

      assert_no_queries do
        assert_not pending.needs_attention?
        assert stale.needs_attention?
        assert_not ready.needs_attention?
        assert failed.needs_attention?
      end
    end
  end

  test "completion counts current failures among the loaded materials in one query" do
    4.times { create_material(@course, status: :error) }
    onboarding = Course::Onboarding.new(@course)
    Material.where(id: onboarding.materials.first.id).update_all(status: :ready)
    create_material(@course, status: :error)

    assert_queries_match(/FROM "materials"/, count: 1) do
      assert_equal 3, onboarding.complete!.failed_count
    end
  end

  test "progression and completion agree across coursework states" do
    [
      [[], 3, false, :home, 0],
      [[:error], 3, false, :home, 1],
      [[:processing], 2, true, nil, nil],
      [[:pending, :error], 2, true, nil, nil],
      [[:ready, :processing], 3, true, :course, 0],
      [[:ready, :error], 3, false, :course, 1]
    ].each do |states, last_step, preparing, destination, failed_count|
      @course.materials.destroy_all
      states.each { |status| create_material(@course, status: status) }
      onboarding = Course::Onboarding.new(@course)

      assert_equal last_step, Course::Onboarding.new(@course, requested_step: "3").step, states.inspect
      assert_equal 2, onboarding.step
      assert_equal 1, Course::Onboarding.new(@course, requested_step: "1").step
      assert_equal preparing, onboarding.preparing?, states.inspect
      if last_step == 2
        assert_raises(Course::Onboarding::MaterialsPreparing) { onboarding.complete!(study_preferences: { study_minutes: 45 }) }
        assert_equal 30, @course.user.reload.study_minutes
      else
        completion = onboarding.complete!
        expected_path = destination == :course ? routes.course_path(@course) : routes.home_path
        assert_equal expected_path, completion.destination
        assert_equal failed_count, completion.failed_count
        assert_equal states.size, completion.material_count
      end
    end
  end

  test "completion lands in the first lesson once the plan has one" do
    create_material(@course, status: :ready)
    path = @course.learning_path
    path.update!(status: :ready, milestones: [ { "title" => "Forces" } ])
    session = path.study_sessions.create!(topic: "Forces", position: 0, minutes: 15)

    completion = Course::Onboarding.new(@course).complete!

    assert_equal routes.lesson_path(session.reload.lesson), completion.destination
    assert_not session.completed?
  end

  test "invalid study preferences cannot start generation" do
    create_material(@course, status: :ready)
    onboarding = Course::Onboarding.new(@course)

    assert_no_enqueued_jobs do
      assert_raises(ActiveRecord::RecordInvalid) { onboarding.complete!(study_preferences: { study_days: [] }) }
    end
    assert_empty @course.learning_path.material_ids
    assert_equal [1, 2, 3, 4, 5], @course.user.reload.study_days
  end

  private
    def routes = Rails.application.routes.url_helpers
end
