require "test_helper"
require "action_cable/test_helper"
require "turbo/broadcastable/test_helper"

class GenerateJobTest < ActiveJob::TestCase
  include Turbo::Broadcastable::TestHelper

  test "a generated lesson announces readiness to the student" do
    path = courses(:physics).create_learning_path!(status: :ready, source_notes: "Newton: force equals mass times acceleration.")
    session = path.study_sessions.create!(position: 0, topic: "Forces", minutes: 15)
    lesson = session.prepare_lesson!

    assert_turbo_stream_broadcasts [ users(:ada), :lesson_updates ], count: 2 do
      GenerateJob.perform_now(lesson)
    end

    assert lesson.reload.ready?
  end

  test "a failed lesson announces its retry state to the waiting student" do
    path = courses(:physics).create_learning_path!(status: :ready, source_notes: "Newton: force equals mass times acceleration.")
    session = path.study_sessions.create!(position: 0, topic: "Forces", minutes: 15)
    lesson = session.prepare_lesson!
    adapter = Class.new(Ai::Client::FakeAdapter) do
      def chat(**) = raise(Generatable::UserError, "Try again.")
    end.new

    assert_turbo_stream_broadcasts [ users(:ada), :lesson_updates ], count: 1 do
      Ai::Client.with_adapter(adapter) do
        assert_raises(Generatable::UserError) { lesson.generate! }
      end
    end

    assert lesson.reload.error?
  end

  test "transient database and upstream failures retry generation" do
    [ ActiveRecord::StatementTimeout, RubyLLM::RateLimitError, Faraday::ConnectionFailed ].each do |error_class|
      summary = courses(:physics).summaries.create!(extra_request: "Motion")
      summary.update_columns(status: "error", error_message: "raw internals")

      summary.stub(:generate!, -> { raise error_class }) do
        assert_enqueued_with(job: GenerateJob, args: [ summary ]) do
          GenerateJob.perform_now(summary)
        end
      end

      assert summary.reload.pending?
      assert_nil summary.error_message
    end
  end

  test "generation reserves one monthly use before enqueuing" do
    summary = summaries(:failed_physics_summary)
    user = summary.course.user

    assert_difference -> { user.reload.ai_usage_count }, 1 do
      assert_enqueued_with(job: GenerateJob, args: [ summary ]) do
        assert summary.retry_later
      end
    end

    assert_equal Time.current.utc.strftime("%Y-%m"), user.reload.ai_usage_month
  end

  test "an exhausted budget stops generation without enqueuing work" do
    summary = summaries(:failed_physics_summary)
    user = summary.course.user
    user.update_columns(ai_usage_month: Time.current.utc.strftime("%Y-%m"), ai_usage_count: Ai::Budget::MONTHLY_LIMITS.fetch(:free))

    assert_no_enqueued_jobs only: GenerateJob do
      assert summary.retry_later
    end

    assert summary.reload.error?
    assert_equal Ai::Budget::EXCEEDED_MESSAGE, summary.error_message
  end

  test "non-transient failures are not retried" do
    summary = courses(:physics).summaries.create!(extra_request: "Motion")

    summary.stub(:generate!, -> { raise Generatable::UserError, "Choose fewer materials." }) do
      assert_no_enqueued_jobs only: GenerateJob do
        assert_raises(Generatable::UserError) { GenerateJob.perform_now(summary) }
      end
    end
  end
end
