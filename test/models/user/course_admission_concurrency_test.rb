require "test_helper"
require "timeout"

class User::CourseAdmissionConcurrencyTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  test "competing requests cannot both consume the final course allowance" do
    user = users(:new_student)
    checked = Queue.new
    resume = Queue.new
    started = Queue.new
    first_user = User.find(user.id)
    allowance = first_user.method(:can_create_course?)
    first_user.define_singleton_method(:can_create_course?) do
      allowed = allowance.call
      checked << true
      resume.pop
      allowed
    end

    first = Thread.new do
      ApplicationRecord.connection_pool.with_connection do
        first_user.create_course!({ name: "Mechanics" })
      end
    end
    Timeout.timeout(10) { checked.pop }
    second = Thread.new do
      ApplicationRecord.connection_pool.with_connection do
        competing = User.find(user.id)
        started << true
        begin
          competing.create_course!({ name: "Calculus" })
        rescue User::CourseLimitExceeded
          :refused
        end
      end
    end
    Timeout.timeout(10) { started.pop }
    second.join(1)
    resume << true
    accepted, refused = Timeout.timeout(10) { [first.value, second.value] }

    assert_equal :refused, refused
    assert_equal "Mechanics", accepted.first.name
    assert accepted.last.accepted?
    assert_equal 1, user.courses.count
    assert_equal 1, user.learning_paths.count
  ensure
    resume << true if resume
    [first, second].compact.each do |thread|
      thread.kill if thread.alive?
      thread.join
    end
    user&.courses&.destroy_all
  end
end
