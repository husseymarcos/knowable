class SyncCourseLearningPathJob < ApplicationJob
  discard_on ActiveJob::DeserializationError

  def perform(course)
    course.sync_learning_path!
  end
end
