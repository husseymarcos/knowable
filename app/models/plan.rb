# The tier of a user's account, and everything that follows from it: how many courses,
# materials, and summaries they may create, and the sentence a student reads when a limit
# refuses a request. Free and Pro are the two tiers; a nil limit means unlimited.
#
# A value, not a record. Plan is built from the tier alone, so it can be tested without a
# subscription; User#pro? stays the one place that reads the billing tables.
class Plan
  TIERS = %i[ free pro ].freeze

  # US dollars, as advertised. Checkout charges whatever the billing provider has configured.
  PRO_MONTHLY_PRICE = 8
  PRO_ANNUAL_PRICE = 72

  FREE_COURSE_LIMIT = 1
  FREE_MATERIAL_LIMIT = 10
  PRO_MATERIAL_LIMIT = 25
  FREE_SUMMARY_LIMIT = 3

  LIMITS = {
    free: { courses: FREE_COURSE_LIMIT, materials: FREE_MATERIAL_LIMIT, summaries: FREE_SUMMARY_LIMIT }.freeze,
    pro: { courses: nil, materials: PRO_MATERIAL_LIMIT, summaries: nil }.freeze
  }.freeze

  # The tier-policy sentence for a refused resource. No materials entry: a material refusal is
  # a batch refusal, and Material::Intake::Result owns that copy.
  REFUSALS = {
    free: {
      courses: "Free accounts are limited to one course. Upgrade to create another.",
      summaries: "Free accounts are limited to #{FREE_SUMMARY_LIMIT} saved documents per course. Upgrade for more room."
    }.freeze,
    pro: {}.freeze
  }.freeze

  def initialize(tier:)
    raise ArgumentError, "unknown plan tier: #{tier.inspect}" unless TIERS.include?(tier)

    @tier = tier
  end

  attr_reader :tier

  def pro? = tier == :pro
  def free? = tier == :free
  def name = pro? ? "Pro" : "Free"

  # The cap for a resource, or nil for unlimited.
  def limit_for(resource)
    LIMITS.fetch(tier).fetch(resource)
  end

  # Room left under the cap for a resource, or nil when unlimited. Callers
  # pass the count they already hold (a loaded collection's size, or one
  # COUNT where enforcement needs it fresh) so display never recounts.
  def remaining_for(resource, current:)
    limit = limit_for(resource)
    limit.nil? ? nil : limit - current
  end

  # Whether a count is still under the cap. An unlimited resource always allows.
  def allows?(resource, current:)
    limit = limit_for(resource)
    limit.nil? || current < limit
  end

  # The refusal sentence for a resource, or nil when the tier has no refusal for it.
  def refusal_for(resource)
    REFUSALS.fetch(tier)[resource]
  end
end
