# The rule for turning uploaded files into Materials, in both directions: what may enter a course,
# and what a student is told when it may not. This is the only place that knows how many files a
# course may hold, that a batch is all-or-nothing, and which types Knowable can read.
#
# The rule is written against three primitives — a name, a MIME type, and a size in bytes — so it
# reads the same for an upload arriving from a form and for an attachment that already exists, and
# so it can be tested without ActiveStorage. The two doors, the materials library and course
# creation, both go through it.
class Material::Intake
  PPTX_TYPE = "application/vnd.openxmlformats-officedocument.presentationml.presentation"
  PPTX_FALLBACK_TYPES = %w[ application/zip application/octet-stream ].freeze
  ACCEPTED_TYPES = [ "application/pdf", "application/vnd.openxmlformats-officedocument.wordprocessingml.document", PPTX_TYPE, "text/plain", "text/markdown" ].freeze
  ACCEPTED_EXTENSIONS = %w[ .pdf .docx .pptx .md .markdown .txt ].freeze
  MAX_SIZE = 20.megabytes

  # The smallest material allowance any plan grants. A course plus a batch that still fits inside
  # it cannot be full on any tier, so a refused batch only needs the plan lookup when this bound
  # is crossed.
  SMALLEST_MATERIAL_ALLOWANCE = Plan::LIMITS.values.filter_map { |limits| limits[:materials] }.min

  def initialize(course)
    @course = course
  end

  # A Result, never an exception. An empty batch is accepted and does nothing: a course may be
  # created with no files, and the materials door decides for itself what empty means.
  #
  # Whether a file may enter depends only on the file, and reading the course's room is a read,
  # so a batch that holds a refused file is answered without the row lock. That keeps a mistake
  # from waiting behind an upload already in flight. The lock is left for the one case that
  # mutates: admitting a batch, where room is measured and records are created together. An
  # empty result needs no room at all, so its slot count is deferred until someone reads it.
  # preview: only the onboarding door passes true, because only its shelf renders a PPTX
  # thumbnail. Every other door (and the default) skips the preview download/unzip entirely.
  def submit(files, preview: false)
    files = Array(files).compact_blank
    return Result.new(outcome: :empty, remaining_slots: deferred_slots) if files.empty?

    rejected = files.filter_map { |file| rejection_for(file) }
    return refused_result(files, rejected) if rejected.any?

    @course.with_lock do
      slots = remaining_slots
      next Result.new(outcome: :course_full, remaining_slots: slots) if files.size > slots

      # Material's after_create_commit enqueues the processing job, and config sets
      # enqueue_after_transaction_commit, so no job runs before this batch commits.
      materials = files.map { |file| create_material(file, preview:) }
      Result.new(outcome: :ok, remaining_slots: slots, materials: materials)
    end
  end

  def remaining_slots
    @course.user.plan.remaining_for(:materials, current: @course.materials.count)
  end

  # Why this file cannot enter a course, or nil if it can. A browser declares the type and
  # ActiveStorage may store a different one, so both readings go through here and agree.
  def self.rejection(name:, content_type:, size:)
    return :unsupported_type unless accepted?(name:, content_type:)
    :too_large if size > MAX_SIZE
  end

  def self.accepted?(name:, content_type:)
    return true if ACCEPTED_TYPES.include?(content_type)
    pptx_name?(name) && PPTX_FALLBACK_TYPES.include?(content_type)
  end

  def self.message_for(reason)
    case reason
    when :unsupported_type then "must be a PDF, DOCX, PPTX, Markdown, or text file"
    when :too_large then "must be smaller than #{ActiveSupport::NumberHelper.number_to_human_size(MAX_SIZE)}"
    end
  end

  # The accept= hint for a file field. The browser filters its own dialog with this; the rule
  # itself does not read it, and never will.
  def self.accept_attribute
    (ACCEPTED_TYPES + ACCEPTED_EXTENSIONS).join(",")
  end

  # Everything the file picker needs, in one value, so the list of types is not maintained twice.
  #
  # The browser's job is to catch obvious mistakes before a slow upload, not to be the rule: it
  # cannot know what is inside a file, so a renamed file passes here and is refused on arrival. It
  # also cannot see a folder's relative path, which is why skip_hidden exists with no server
  # counterpart — a webkitdirectory upload sends the bare filename and nothing else.
  def self.picker_payload(course, remaining: nil)
    {
      mime_types: ACCEPTED_TYPES,
      extensions: ACCEPTED_EXTENSIONS,
      max_bytes: MAX_SIZE,
      # A display caller that already computed the room passes it in; absent one,
      # intake reads it fresh here.
      remaining: remaining.nil? ? new(course).remaining_slots : remaining,
      # Client policy. The server never sees the path, and its human size helper counts in 1024
      # while the browser counts in 1000.
      skip_hidden: true,
      size_base: 1000
    }
  end

  # The data attributes the file picker reads, in the shape views spread
  # into a form's data:. A display caller that already computed the room
  # passes it in; absent one, intake reads it fresh here.
  def self.picker_data(course, remaining: nil)
    { course_file_picker_rule_value: picker_payload(course, remaining: remaining).to_json }
  end

  def self.pptx_name?(name)
    name.to_s.downcase.end_with?(".pptx")
  end

  private
    def create_material(file, preview: false)
      material = @course.materials.new(file: file)
      material.preview_requested = true if preview
      material.save!
      material.persist_preview_request! if preview
      material
    end

    # A full course keeps its refusal ahead of the file's, as it did while this check lived under
    # the lock. The plan is only consulted when the course and batch could cross the smallest
    # allowance; below that bound no tier can be full, so the lookup is skipped.
    def refused_result(files, rejected)
      count = @course.materials.count
      if count + files.size > SMALLEST_MATERIAL_ALLOWANCE
        slots = @course.user.plan.remaining_for(:materials, current: count)
        return Result.new(outcome: :course_full, remaining_slots: slots) if files.size > slots
      end

      Result.new(outcome: :rejected, remaining_slots: slots || deferred_slots, rejected: rejected)
    end

    def deferred_slots
      -> { remaining_slots }
    end

    def rejection_for(file)
      name = file.original_filename
      reason = self.class.rejection(name: name, content_type: file.content_type, size: file.size)
      { filename: name, reason: reason, message: self.class.message_for(reason) } if reason
    end
end
