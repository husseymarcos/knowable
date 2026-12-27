class Courses::MaterialsSignaturesController < ApplicationController
  # The poller only needs to know whether the materials frame would render
  # differently now; the digest is built from one pluck of the user-scoped
  # course LEFT JOINed to its materials and their blobs (with filenames, for
  # the lessons citing each file; the course id row doubles as the 404 check)
  # and one pluck of the path's milestones with the sessions' positions folded
  # in as a group_concat subquery.
  def show
    plucked = Current.user.courses.where(id: params[:course_id])
      .left_joins(materials: { file_attachment: :blob })
      .order("materials.id")
      .pluck("courses.id", "materials.id", "materials.status", "materials.updated_at", "active_storage_blobs.filename")
    return render(json: { error: "not_found" }, status: :not_found) if plucked.empty?

    course_id = plucked.first.first
    # A course with no materials yields one LEFT JOIN row with a nil material;
    # it proves the course exists but must not enter the digest or counts.
    plucked = plucked.reject { |_course_id, id, _status, _updated_at, _filename| id.nil? }
    rows = plucked.map { |_course_id, id, status, updated_at, _filename| [ id, status, updated_at ] }

    positions_sql = "(SELECT group_concat(position, ',' ORDER BY position) " \
      "FROM study_sessions WHERE learning_path_id = learning_paths.id)"
    _path_id, milestones, positions_concat = LearningPath.where(course_id: course_id)
      .pluck(:id, :milestones, Arel.sql(positions_sql))
      .first || [ nil, nil, nil ]
    positions = positions_concat.to_s.split(",").map(&:to_i)
    counts_by_source = Course::Overview.lessons_counts_by_source(milestones || [], positions)
    counts_by_material_id = plucked.to_h do |_course_id, id, _status, _updated_at, filename|
      name = File.basename(filename.to_s, File.extname(filename.to_s))
      [ id, counts_by_source[Course::Overview.source_key_for(name)] ]
    end

    render json: { signature: Course::Overview.materials_signature_for(rows, counts_by_material_id, today: Current.study_clock.today) }
  end
end
