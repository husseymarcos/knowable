class Courses::MaterialsSignaturesController < ApplicationController
  # The poller only needs to know whether the materials frame would render
  # differently now; the digest is built from one pluck of the materials
  # rows (with filenames, for the lessons citing each file) and one pluck
  # of the path's milestones with the sessions' positions folded in as a
  # group_concat subquery.
  def show
    course = Current.user.courses.find_by(id: params[:course_id])
    return render(json: { error: "not_found" }, status: :not_found) unless course

    plucked = course.materials.order(:id).left_joins(file_attachment: :blob)
      .pluck(:id, :status, :updated_at, "active_storage_blobs.filename")
    rows = plucked.map { |id, status, updated_at, _filename| [ id, status, updated_at ] }

    positions_sql = "(SELECT group_concat(position, ',' ORDER BY position) " \
      "FROM study_sessions WHERE learning_path_id = learning_paths.id)"
    _path_id, milestones, positions_concat = LearningPath.where(course_id: course.id)
      .pluck(:id, :milestones, Arel.sql(positions_sql))
      .first || [ nil, nil, nil ]
    positions = positions_concat.to_s.split(",").map(&:to_i)
    counts_by_source = Course::Overview.lessons_counts_by_source(milestones || [], positions)
    counts_by_material_id = plucked.to_h do |id, _status, _updated_at, filename|
      name = File.basename(filename.to_s, File.extname(filename.to_s))
      [ id, counts_by_source[Course::Overview.source_key_for(name)] ]
    end

    render json: { signature: Course::Overview.materials_signature_for(rows, counts_by_material_id, today: Current.study_clock.today) }
  end
end
