class Course::Onboarding
  class MaterialsPreparing < StandardError; end
  Completion = Data.define(:destination, :material_count, :failed_count)

  # The course and its coursework, read once by whoever builds this value.
  attr_reader :course, :materials

  def initialize(course, materials: nil, requested_step: nil)
    @course = course
    @materials = materials || course.materials.to_a
    @requested_step = requested_step
  end

  # The step this request shows. The controller builds one onboarding value and
  # passes it on, so material state is derived once instead of in every view.
  def step
    return 1 unless course.persisted?
    return 1 if @requested_step == "1"
    return 3 if @requested_step == "3" && coursework_state != :preparing

    2
  end

  def preparing? = materials.any?(&:in_flight?)

  def coursework_state
    if materials.any?(&:ready?)
      :ready
    elsif preparing?
      :preparing
    elsif materials.empty?
      :empty
    elsif materials.any?(&:needs_attention?)
      :needs_attention
    else
      :complete
    end
  end

  def complete!(study_preferences: nil)
    raise MaterialsPreparing if coursework_state == :preparing

    course.user.update!(study_preferences) if study_preferences
    course.sync_learning_path! if coursework_state == :ready

    Completion.new(destination: destination, material_count: materials.size,
      failed_count: course.materials.needs_attention.where(id: materials.map(&:id)).count)
  end

  private
    # Where the student lands, always as a path: the first lesson once the plan has
    # one, the course while its plan is generated, and home when there is nothing
    # to study yet.
    def destination
      first_session = course.learning_path&.study_sessions&.unfinished&.order(:position, :id)&.first
      if first_session
        routes.lesson_path(first_session.prepare_lesson!)
      elsif coursework_state == :ready
        routes.course_path(course)
      else
        routes.home_path
      end
    end

    def routes = Rails.application.routes.url_helpers
end
