require "test_helper"
require "timeout"

class Material::IntakeConcurrencyTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  test "competing uploads cannot both consume the final material slot" do
    course = courses(:compilers)
    limit = course.user.plan.limit_for(:materials)
    (limit - course.materials.count - 1).times do |index|
      create_material(course, filename: "existing-#{index}.txt")
    end
    validating = Queue.new
    resume = Queue.new
    started = Queue.new
    first_file = upload("first.txt")
    filename = first_file.method(:original_filename)
    paused = false
    first_file.define_singleton_method(:original_filename) do
      unless paused
        paused = true
        validating << true
        resume.pop
      end
      filename.call
    end

    first = Thread.new do
      ApplicationRecord.connection_pool.with_connection do
        Material::Intake.for(Course.find(course.id)).submit([first_file])
      end
    end
    Timeout.timeout(10) { validating.pop }
    second = Thread.new do
      ApplicationRecord.connection_pool.with_connection do
        intake = Material::Intake.for(Course.find(course.id))
        started << true
        intake.submit([upload("second.txt")])
      end
    end
    Timeout.timeout(10) { started.pop }
    second.join(1)
    resume << true
    results = Timeout.timeout(10) { [first.value, second.value] }

    assert_equal [:course_full, :ok], results.map(&:outcome).sort
    assert_equal limit, course.materials.count
    assert_equal 0, results.find { |result| !result.accepted? }.remaining_slots
  ensure
    resume << true if resume
    [first, second].compact.each do |thread|
      thread.kill if thread.alive?
      thread.join
    end
  end

  private
    def upload(name)
      Rack::Test::UploadedFile.new(StringIO.new("notes"), "text/plain", true, original_filename: name)
    end
end
