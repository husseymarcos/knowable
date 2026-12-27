class Onboardings::SignaturesController < ApplicationController
  # The poller only needs to know whether the coursework panel would render
  # differently now; the digest is built from one pluck of the user-scoped
  # course LEFT JOINed to its materials. A course with no materials yields
  # one row with nil material columns, so that row is dropped before the
  # digest: feeding it in would flip the empty state to :complete.
  def show
    rows = Current.user.courses
      .where(id: session[:onboarding_course_id])
      .left_outer_joins(:materials)
      .order(Material.arel_table[:id].asc)
      .pluck(Course.arel_table[:id], Material.arel_table[:id], Material.arel_table[:status], Material.arel_table[:updated_at])
    return render(json: { error: "not_found" }, status: :not_found) if rows.empty?

    material_rows = rows.filter_map do |_course_id, material_id, status, updated_at|
      [ material_id, status, updated_at ] if material_id
    end
    render json: { signature: Course::Onboarding.signature_for(material_rows) }
  end
end
