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

  # The onboarding shelf as its doors load it: the course's materials
  # newest first with preview images preloaded, or none before the course
  # exists. Every upload door builds the shelf through here so the
  # preload cannot drift between them.
  def self.load(course, requested_step: nil)
    materials = course&.persisted? ? Material.preload_preview_images(course.materials.with_attached_file.reverse_chronologically.load) : []
    new(course, materials: materials, requested_step: requested_step)
  end

  # Files left under the plan's material cap, from the shelf already loaded.
  def remaining_materials = course.user.plan.remaining_for(:materials, current: materials.size)

  # The file picker's data attributes for the uploaded shelf, threading
  # the room already computed above so display recounts nothing.
  def material_picker_data = Material::Intake.picker_data(course, remaining: remaining_materials)

  # The step this request shows. The controller builds one onboarding value and
  # passes it on, so material state is derived once instead of in every view.
  def step
    return 1 unless course.persisted?
    return 1 if @requested_step == "1"
    return 3 if @requested_step == "3" && coursework_state != :preparing

    2
  end

  # Digest of everything the coursework panel can show changing: each file's
  # raw status, the status its tile actually renders (a file stuck in flight
  # past STALE_AFTER renders as needing attention, with no write), its
  # updated_at, and the coursework_state the actions row renders. Rows are
  # [id, status, updated_at] triples, so the endpoint can feed it straight
  # from one pluck while the view feeds it the already-loaded materials.
  def self.signature_for(rows, now: Time.current)
    entries = rows.sort_by { |id, _status, _updated_at| id.to_i }.map do |id, status, updated_at|
      effective = Generatable.effective_status(status, updated_at, now: now)
      "#{id}:#{status}:#{effective}:#{updated_at&.iso8601(6)}"
    end

    state = if rows.any? { |_id, status, _updated_at| status == "ready" }
              :ready
    elsif rows.any? { |_id, status, _updated_at| %w[pending processing].include?(status) }
              :preparing
    elsif rows.empty?
              :empty
    elsif rows.any? { |_id, status, updated_at| Generatable.effective_status(status, updated_at, now: now) == "needs_attention" }
              :needs_attention
    else
              :complete
    end

    Digest::SHA256.hexdigest(([state.to_s] + entries).join("|"))
  end
  private_class_method :signature_for

  # The coursework panel's polling digest from one pluck of the
  # user-scoped course LEFT JOINed to its materials. A course with no
  # materials yields one row with nil material columns, so that row is
  # dropped before the digest: feeding it in would flip the empty state
  # to :complete. Returns nil when the course is not the user's.
  def self.signature_for_course(user:, course_id:, now: Time.current)
    rows = user.courses
      .where(id: course_id)
      .left_outer_joins(:materials)
      .order(Material.arel_table[:id].asc)
      .pluck(Course.arel_table[:id], Material.arel_table[:id], Material.arel_table[:status], Material.arel_table[:updated_at])
    return if rows.empty?

    material_rows = rows.filter_map do |_course_id, material_id, status, updated_at|
      [ material_id, status, updated_at ] if material_id
    end
    signature_for(material_rows, now: now)
  end

  def materials_signature(now: Time.current)
    self.class.send(:signature_for, materials.map { |material| [ material.id, material.status, material.updated_at ] }, now: now)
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
