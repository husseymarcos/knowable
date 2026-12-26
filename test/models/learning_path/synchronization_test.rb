require "test_helper"

class LearningPath::SynchronizationTest < ActiveSupport::TestCase
  test "course creates an empty path and processed uploads automatically build and update it" do
    # PrepareLessonsJob only prepares sessions due today or tomorrow, and the
    # fixture studies weekdays, so a weekend run would leave the first session
    # without a lesson. Keep the schedule inside the prefetch window every day.
    users(:new_student).update!(study_days: (0..6).to_a)
    course = users(:new_student).courses.create!(name: "Mechanics")
    path = course.learning_path
    assert path.pending?
    assert_empty path.study_sessions

    first = nil
    perform_enqueued_jobs { first = create_material(course, content: "Forces and acceleration") }
    assert path.reload.ready?
    assert_equal [first.id], path.material_ids
    session = path.study_sessions.first
    session.update!(completed_at: Time.current)
    lesson = session.reload.lesson
    assert lesson.ready?
    perform_enqueued_jobs

    second = nil
    perform_enqueued_jobs { second = create_material(course, content: "Energy and momentum") }
    assert_equal [first.id, second.id], path.reload.material_ids
    assert_equal lesson.id, session.reload.lesson.id
    assert session.completed?
    assert path.coursework_updates.where(automatic: true).all? { |update| update.applied_at.present? }
    count = path.study_sessions.count
    2.times { SyncCourseLearningPathJob.perform_now(course) }
    perform_enqueued_jobs
    assert_equal count, path.study_sessions.count
  end

  test "direct generation catches up materials arriving during the path and automatic update" do
    course = courses(:physics)
    first = materials(:physics_notes)
    path = course.create_learning_path!(material_ids: [first.id])
    second = third = nil
    adapter = path_adapter do
      second = create_material(course, content: "Energy and momentum")
      second.process!
      LearningPath::Synchronization.new(course).sync!
    end
    Ai::Client.with_adapter(adapter) { path.generate! }
    update = path.coursework_updates.sole
    assert update.automatic?
    assert_equal [first.id, second.id].sort, update.material_ids.sort

    session = path.study_sessions.first
    session.update!(completed_at: Time.current)
    adapter = path_adapter do
      third = create_material(course, content: "Waves and oscillations")
      third.process!
      LearningPath::Synchronization.new(course).sync!
    end
    Ai::Client.with_adapter(adapter) { update.generate! }
    assert update.reload.applied_at.present?
    assert_equal [first.id, second.id].sort, path.reload.material_ids.sort
    catch_up = path.coursework_updates.where(applied_at: nil).sole
    assert_equal [first.id, second.id, third.id].sort, catch_up.material_ids.sort

    catch_up.generate!
    count = path.study_sessions.count
    2.times { catch_up.generate!; path.generate! }
    assert_equal [first.id, second.id, third.id].sort, path.reload.material_ids.sort
    assert_equal count, path.study_sessions.count
    assert session.reload.completed?
    assert_empty path.coursework_updates.where(applied_at: nil)
  end

  test "an older manual proposal preserves coursework added by a newer automatic update" do
    course = courses(:physics)
    first = materials(:physics_notes)
    path = course.create_learning_path!(material_ids: [first.id])
    path.generate!
    manual = path.coursework_updates.create!(material_ids: [first.id], automatic: false)
    manual.generate!

    second = create_material(course, filename: "energy.txt", content: "Conservation of energy")
    second.process!
    automatic = path.coursework_updates.create!(material_ids: [first.id, second.id], automatic: true,
      status: :ready, milestones: [{ "title" => "Conserve energy", "minutes" => 15 }])
    automatic.apply!
    session = path.study_sessions.find_by!(topic: "Conserve energy")

    manual.apply!

    assert_equal [first.id, second.id].sort, path.reload.material_ids.sort
    assert_includes path.source_notes, "Conservation of energy"
    assert_equal [first.id, second.id].sort, path.source_references.map { |source| source.fetch("material_id") }.sort
    lesson = session.prepare_lesson!
    lesson.generate!
    assert_includes lesson.reload.source_notes, "Conservation of energy"
    assert_equal path.source_references, lesson.source_references
    assert_no_difference "StudySession.count" do
      manual.apply!
      assert_equal :unchanged, course.sync_learning_path!.status
    end
  end

  test "a narrower proposal adds topics without replacing retained coursework context" do
    course = courses(:physics)
    first = materials(:physics_notes)
    second = create_material(course, filename: "energy.txt", content: "Conservation of energy")
    second.process!
    path = course.create_learning_path!(material_ids: [first.id, second.id])
    path.generate!
    update = path.coursework_updates.create!(material_ids: [first.id], automatic: false,
      status: :ready, milestones: [{ "title" => "Another application", "minutes" => 15 }])

    update.apply!

    assert update.reload.applied_at.present?
    assert_equal [first.id, second.id].sort, path.reload.material_ids.sort
    assert_includes path.source_notes, "Conservation of energy"
    assert path.study_sessions.exists?(topic: "Another application")
  end

  test "an oversized combined selection cannot publish topics or mark a proposal applied" do
    course = courses(:physics)
    first = materials(:physics_notes)
    path = course.create_learning_path!(material_ids: [first.id])
    path.generate!
    update = path.coursework_updates.create!(material_ids: [], automatic: false,
      status: :ready, milestones: [{ "title" => "Another application", "minutes" => 15 }])
    oversized = Course::Index::Notes.new(text: "x" * (Summary::MAX_SOURCE_LENGTH + 1), sources: [])
    course.index.stub(:notes_for, oversized) do
      assert_no_difference "StudySession.count" do
        assert_raises(RuntimeError) { LearningPath::Synchronization.new(course).apply!(update) }
      end
    end

    assert_nil update.reload.applied_at
    assert_equal [first.id], path.reload.material_ids
    assert_not path.milestones.any? { |item| item.fetch("title") == "Another application" }
  end

  test "a superseded successful generation cannot publish or continue synchronization" do
    course = courses(:physics)
    path = course.create_learning_path!(material_ids: [materials(:physics_notes).id])
    adapter = path_adapter do
      path.update!(updated_at: 11.minutes.ago)
      assert path.retry_later
    end
    Ai::Client.with_adapter(adapter) { path.generate! }
    assert path.reload.pending?
    assert_empty path.study_sessions
    assert_empty path.coursework_updates
    path.generate!
    assert path.reload.ready?
    assert_equal 2, path.study_sessions.count
  end

  test "lessons are prepared before opening and repeated preparation reuses them" do
    users(:new_student).update!(study_days: (0..6).to_a)
    course = users(:new_student).courses.create!(name: "Mechanics")
    perform_enqueued_jobs { create_material(course, content: "Forces and acceleration") }
    path = course.learning_path.reload
    assert path.study_sessions.all? { |session| session.lesson&.ready? }
    assert_no_difference ["Lesson.count", "LessonRevision.count"] do
      perform_enqueued_jobs { 2.times { PrepareLessonsJob.perform_now(path) } }
    end
  end

  test "outstanding automatic work suppresses duplicates without applying manual updates" do
    course = courses(:physics)
    first = materials(:physics_notes)
    path = course.create_learning_path!(material_ids: [first.id])
    path.generate!
    second = create_material(course, status: :ready)
    manual = path.coursework_updates.create!(material_ids: [first.id], automatic: false, status: :ready)
    synchronization = LearningPath::Synchronization.new(course)
    synchronization.sync!
    automatic = path.coursework_updates.where(automatic: true).sole
    assert_equal [first.id, second.id].sort, automatic.material_ids.sort

    [:pending, :generating, :ready].each do |status|
      automatic.update!(status: status)
      assert_no_difference "CourseworkUpdate.count" do
        assert_no_enqueued_jobs { synchronization.sync! }
      end
    end
    synchronization.generated!(manual)
    assert_nil manual.reload.applied_at
    assert_equal [first.id], path.reload.material_ids
    automatic.update!(source_notes: "Updated notes")
    synchronization.generated!(automatic)
    assert automatic.reload.applied_at.present?
    assert_equal [first.id, second.id].sort, path.reload.material_ids.sort
    assert_equal "Updated notes", path.source_notes
    assert_nil manual.reload.applied_at
  end

  test "a superseded automatic update cannot apply or continue synchronization" do
    course = courses(:physics)
    first = materials(:physics_notes)
    path = course.create_learning_path!(material_ids: [first.id])
    path.generate!
    second = create_material(course, status: :ready)
    LearningPath::Synchronization.new(course).sync!
    update = path.coursework_updates.sole
    adapter = path_adapter do
      update.update!(updated_at: 11.minutes.ago)
      assert update.retry_later
    end
    Ai::Client.with_adapter(adapter) { update.generate! }
    assert update.reload.pending?
    assert_nil update.applied_at
    assert_equal [first.id], path.reload.material_ids
    assert_equal 1, path.coursework_updates.count
    update.generate!
    assert update.reload.applied_at.present?
    assert_equal [first.id, second.id].sort, path.reload.material_ids.sort
  end

  test "the selection rule accepts only this course's processed coursework" do
    course = users(:new_student).courses.create!(name: "Mechanics")
    ready = create_material(course, status: :ready)
    pending = create_material(course, status: :pending)
    foreign = create_material(courses(:physics), status: :ready)
    synchronization = LearningPath::Synchronization.new(course)

    assert_predicate synchronization.sync!(material_ids: [ pending.id ]), :invalid?
    assert_predicate synchronization.sync!(material_ids: [ foreign.id ]), :invalid?
    assert_predicate synchronization.sync!(material_ids: [ ready.id, foreign.id ]), :invalid?
    assert_empty course.learning_path.material_ids

    assert_equal :updating, synchronization.sync!(material_ids: [ ready.id ]).status
    assert_equal [ ready.id ], course.learning_path.reload.material_ids
  end

  test "an empty selection means every processed file" do
    course = users(:new_student).courses.create!(name: "Mechanics")
    first = create_material(course, status: :ready)
    second = create_material(course, status: :ready)
    create_material(course, status: :pending)

    result = course.sync_learning_path!(material_ids: [])

    assert_equal :updating, result.status
    assert_equal [ first.id, second.id ], course.learning_path.reload.material_ids
  end

  test "an explicit request updates a ready path even when it names the same coursework" do
    course = courses(:physics)
    notes = materials(:physics_notes)
    path = course.create_learning_path!(material_ids: [ notes.id ])
    path.update!(status: :ready)

    result = course.sync_learning_path!(material_ids: [ notes.id ], automatic: false)

    assert_equal :proposed, result.status
    update = path.coursework_updates.sole
    assert_not update.automatic?
    assert_equal [ notes.id ], update.material_ids
  end

  test "an automatic apply failure marks the update errored and unfreezes later automatic syncs" do
    course = courses(:physics)
    first = materials(:physics_notes)
    path = course.create_learning_path!(material_ids: [ first.id ])
    path.generate!
    create_material(course, status: :ready)
    update = path.coursework_updates.create!(material_ids: [], automatic: true, status: :ready,
      milestones: [ { "title" => "Another application", "minutes" => 15 } ])
    oversized = Course::Index::Notes.new(text: "x" * (Summary::MAX_SOURCE_LENGTH + 1), sources: [])

    course.index.stub(:notes_for, oversized) do
      assert_raises(RuntimeError) { LearningPath::Synchronization.new(course).generated!(update) }
    end

    assert update.reload.error?
    assert_nil update.applied_at
    assert_equal "Choose fewer materials for this update.", update.error_message
    refute path.coursework_updates.where(automatic: true, applied_at: nil)
      .where(status: %i[pending generating ready]).exists?

    assert_difference -> { path.coursework_updates.count }, 1 do
      assert_equal :updating, LearningPath::Synchronization.new(course).sync!.status
    end
    assert path.coursework_updates.where(automatic: true, applied_at: nil).order(:id).last.pending?
  end

  test "reconcile reads the current path instead of a cached association" do
    course = courses(:physics)
    notes = materials(:physics_notes)
    path = course.create_learning_path!(material_ids: [ notes.id ])
    path.update!(status: :ready)
    course.learning_path

    LearningPath.where(id: path.id).update_all(status: "pending", material_ids: [])

    assert_equal :updating, course.sync_learning_path!.status
    assert_equal [ notes.id ], path.reload.material_ids
  end

  test "reconcile refreshes a loaded path association after a concurrent update" do
    course = courses(:physics)
    first = materials(:physics_notes)
    path = course.create_learning_path!(material_ids: [ first.id ])
    path.update!(status: :ready)
    course.learning_path
    second = create_material(course, status: :ready)

    LearningPath.where(id: path.id).update_all(material_ids: [ first.id, second.id ].sort)

    assert_equal :unchanged, course.sync_learning_path!.status
    assert_equal [ first.id, second.id ].sort, course.learning_path.material_ids
  end

  test "generating a path enqueues lesson preparation exactly once" do
    course = courses(:physics)
    path = course.create_learning_path!(material_ids: [ materials(:physics_notes).id ])

    assert_enqueued_jobs 1, only: PrepareLessonsJob do
      path.generate!
    end
    assert path.reload.ready?
    assert_predicate path.study_sessions, :exists?
  end

  test "applying a manual update enqueues lesson preparation exactly once" do
    course = courses(:physics)
    first = materials(:physics_notes)
    path = course.create_learning_path!(material_ids: [ first.id ])
    path.generate!
    update = path.coursework_updates.create!(material_ids: [ first.id ], automatic: false, status: :ready, milestones: [
      { "title" => "Another application", "minutes" => 15 },
      { "title" => "A second application", "minutes" => 15 }
    ])

    assert_enqueued_jobs 1, only: PrepareLessonsJob do
      update.apply!
    end
    assert update.reload.applied_at.present?
    assert path.study_sessions.exists?(topic: "A second application")
  end

  private
    def path_adapter(&callback)
      Class.new(Ai::Client::FakeAdapter) do
        attr_accessor :on_path

        def chat(**arguments)
          if arguments.fetch(:instructions).start_with?("TEACH_PATH")
            callback, self.on_path = on_path, nil
            callback&.call
          end
          super
        end
      end.new.tap { |adapter| adapter.on_path = callback }
    end
end
