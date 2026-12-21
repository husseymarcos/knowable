# The inclusions a plan card lists, in the order a student meets them: the study workflow
# first, then the uploaded files behind it.
#
# Saved documents remain accessible but are no longer promoted as a tier benefit.
# Both the landing preview and /pricing render this, so the two pages cannot disagree about
# what a tier includes. Every advertised number comes from Plan: courses and uploaded files.
# Lessons, practice and Nova carry no tier check, so they are listed without a limit.
module PlansHelper
  # Whether the yearly plan is actually configured. The pricing page uses this to avoid offering a
  # button that checkout would refuse; Billing::CheckoutsController reads the same credential.
  def annual_billing_available?
    Rails.application.credentials.lemon_squeezy&.annual_variant_id.present?
  end

  # One line per plan, as a student would read it rather than as the domain names it.
  def plan_summary_line(tier:)
    tier.to_s == "pro" ? "Keep a daily study plan running across every course." : "Start a daily study plan for one course."
  end

  def plan_inclusions(tier:)
    plan = Plan.new(tier: tier)

    [
      course_scope(plan.limit_for(:courses)),
      "A daily study plan of short lessons, with practice",
      "Nova inside every lesson, plus lesson downloads",
      material_scope(plan.limit_for(:materials))
    ]
  end

  private
    def course_scope(limit)
      limit.nil? ? "Unlimited courses" : pluralize(limit, "course")
    end

    def material_scope(limit)
      "Up to #{pluralize(limit, "uploaded file")} per course"
    end
end
