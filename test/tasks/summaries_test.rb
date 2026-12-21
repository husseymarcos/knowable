require "test_helper"
require "rake"

class SummariesTaskTest < ActiveSupport::TestCase
  test "launch regeneration only queues ready legacy records and preserves share access identity" do
    Rails.application.load_tasks unless Rake::Task.task_defined?("summaries:regenerate_html")
    legacy = courses(:physics).summaries.create!(title: "Old notes", status: :ready, content: { "sections" => [] })
    legacy.share!
    token = legacy.share_token
    task = Rake::Task["summaries:regenerate_html"]

    assert_enqueued_with(job: GenerateJob, args: [legacy]) { task.invoke }

    assert legacy.reload.pending?
    assert_equal({}, legacy.content)
    assert_equal token, legacy.share_token
    assert legacy.shared?
    assert_equal courses(:physics), legacy.course
    assert summaries(:physics_summary).reload.ready?
    assert summaries(:failed_physics_summary).reload.error?

    task.reenable
    assert_no_enqueued_jobs(only: GenerateJob) { task.invoke }
  ensure
    task&.reenable
  end
end
