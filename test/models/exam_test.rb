require "test_helper"

class ExamTest < ActiveSupport::TestCase
  setup do
    travel_to Time.utc(2026, 10, 10, 12)
    @user = users(:ada)
    @course = @user.courses.create!(name: "Exam pace")
    @path = @course.learning_path
    @path.update!(status: :ready)
    @sessions = 10.times.map do |position|
      @path.study_sessions.create!(position: position, topic: "Topic #{position}", minutes: 15)
    end
    @exam = @course.exams.create!(title: "Final", date: Date.new(2026, 10, 15))
    @starts_on = Date.new(2026, 10, 5)
    @today = Date.new(2026, 10, 10)
  end

  test "sessions are loaded once per exam instance until positions change" do
    assert_equal 10, @exam.topics_total

    assert_no_queries do
      assert_equal 10, @exam.topics_total
      assert_equal 0, @exam.topics_done
    end

    @exam.positions = [ 0, 1 ]
    assert_equal 2, @exam.topics_total
  end

  test "passed sessions are filtered by covers? and put in plan order without querying" do
    @sessions[3].update_columns(scheduled_on: Date.new(2026, 10, 1), completed_at: Time.utc(2026, 10, 1, 12))
    exam = Exam.find(@exam.id)
    exam.positions = [ 1, 3 ]

    assert_no_queries do
      loaded = @sessions.reverse
      # Plan order is [scheduled_on, position, id]: the earlier-scheduled
      # position 3 comes before the unscheduled position 1.
      assert_equal [ @sessions[3].id, @sessions[1].id ], loaded.select { |session| exam.covers?(session) }.sort_by(&:plan_position).map(&:id)
      assert_equal 2, exam.topics_total(sessions: loaded)
      assert_equal 1, exam.topics_done(sessions: loaded)
      assert_equal 50, exam.readiness(sessions: loaded)
    end
  end

  test "passed sessions do not replace the memoized database read" do
    exam = Exam.find(@exam.id)
    assert_equal 10, exam.topics_total(sessions: @sessions)

    exam.positions = [ 0, 1 ]
    assert_queries_match(/FROM "study_sessions"/, count: 1) do
      assert_equal 2, exam.topics_total
    end
  end

  test "sessions loads study sessions in a single join query without loading the full path" do
    sqls = []
    callback = ->(_name, _start, _finish, _id, payload) { sql = payload[:sql].to_s; sqls << sql if sql.include?("study_sessions") || sql.include?("learning_paths") }
    exam = Exam.find(@exam.id)
    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { assert_equal 10, exam.topics_total }

    assert_equal 1, sqls.size, "expected a single study_sessions query: #{sqls.inspect}"
    assert sqls.none? { |sql| sql.include?("source_notes") }, "must not load the source_notes payload: #{sqls.inspect}"
    assert sqls.first.include?("learning_paths"), "expected a join to learning_paths: #{sqls.inspect}"
  end

  test "sessions are empty when the course has no learning path" do
    @path.destroy!

    assert_equal [], Exam.find(@exam.id).sessions
  end

  test "ahead when readiness is more than ten points above the even pace" do
    @sessions.first(8).each { |session| session.update!(completed_at: Time.current) }

    assert_equal 50, @exam.expected(@today, @starts_on)
    assert_equal :ahead, @exam.pace(@today, @starts_on)
  end

  test "on pace when readiness is within ten points of the even pace" do
    @sessions.first(5).each { |session| session.update!(completed_at: Time.current) }

    assert_equal 50, @exam.expected(@today, @starts_on)
    assert_equal :on_pace, @exam.pace(@today, @starts_on)
  end

  test "behind when readiness is more than ten points below the even pace" do
    @sessions.first(2).each { |session| session.update!(completed_at: Time.current) }

    assert_equal 50, @exam.expected(@today, @starts_on)
    assert_equal :behind, @exam.pace(@today, @starts_on)
  end

  test "record_check_in! saves the outcome and drops the final from the period" do
    period = active_period(final_exam_ids: [ @exam.id ])

    assert_nil @exam.record_check_in!(outcome: "good")

    assert_equal "good", @exam.reload.outcome
    assert_empty ExamPeriod.find(period.id).final_exam_ids
  end

  test "record_check_in! creates a retake and replaces the final in the period" do
    period = active_period(final_exam_ids: [ @exam.id ])
    retake_on = Date.new(2026, 10, 18)

    retake = @exam.record_check_in!(outcome: "rough", retake: true, retake_on: retake_on.iso8601)

    assert_equal "rough", @exam.reload.outcome
    assert_equal "Exam pace retake", retake.title
    assert_equal retake_on, retake.date
    assert_equal @exam, retake.retake_of
    assert_equal [ retake.id ], ExamPeriod.find(period.id).final_exam_ids
  end

  test "record_check_in! rejects an unknown answer before saving anything" do
    assert_no_difference -> { Exam.count } do
      assert_raises(Exam::InvalidCheckIn) do
        @exam.record_check_in!(outcome: "great")
      end
    end

    assert_nil @exam.reload.outcome
  end

  test "record_check_in! requires a retake date from today or later" do
    [ nil, "2026-10-09", "not-a-date" ].each do |retake_on|
      assert_no_difference -> { Exam.count } do
        assert_raises(Exam::RetakeDateRequired) do
          @exam.record_check_in!(outcome: "rough", retake: true, retake_on: retake_on)
        end
      end

      assert_nil @exam.reload.outcome
    end
  end

  private
    def active_period(attributes = {})
      @user.exam_periods.create!({
        starts_on: Date.new(2026, 10, 5), ends_on: Date.new(2026, 10, 20),
        break_ends_on: Date.new(2026, 10, 27), daily_minutes: 120, paused_course_ids: []
      }.merge(attributes))
    end
end
