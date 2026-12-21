# What happened to a batch of uploads. The interface between Material::Intake and everything that
# wants to add files to a course: a controller, a test, or a course being created.
class Material::Intake::Result
  def initialize(outcome:, remaining_slots:, materials: [], rejected: [])
    @outcome = outcome
    @remaining_slots = remaining_slots
    @materials = materials
    @rejected = rejected
  end

  attr_reader :outcome, :materials, :rejected

  # An empty batch needs no room, so Intake does not read it. Such a result carries a callable
  # instead of a number; the first read measures the room and caches it.
  def remaining_slots
    @remaining_slots = @remaining_slots.call if @remaining_slots.respond_to?(:call)
    @remaining_slots
  end

  # :empty counts as accepted. A course may be created with no files; the materials door asks
  # #empty? separately when it wants to complain about it.
  def accepted?
    outcome == :ok || outcome == :empty
  end

  def empty?
    outcome == :empty
  end

  # The sentence a student reads, whichever way the batch was refused. nil when accepted, so a
  # caller can write `alert: result.message` and mean it.
  def message
    return if accepted?
    return @rejected.map { |rejection| "#{rejection[:filename]}: #{rejection[:message]}" }.to_sentence if @rejected.any?

    # Not #zero?: a course can already hold more than the plan allows, and that is still "full".
    slots = remaining_slots
    if slots.positive?
      "Choose up to #{slots} #{'file'.pluralize(slots)} per course."
    else
      "This course has reached its file limit."
    end
  end
end
