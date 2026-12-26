class Courses::MaterialsSignaturesController < ApplicationController
  # The poller only needs to know whether the materials frame would render
  # differently now; the digest is built from one pluck of the materials
  # rows (with filenames, for the lessons citing each file), the path's
  # milestones, and the sessions' positions.
  def show
    course = Current.user.courses.find_by(id: params[:course_id])
    return render(json: { error: "not_found" }, status: :not_found) unless course

    plucked = course.materials.order(:id).left_joins(file_attachment: :blob)
      .pluck(:id, :status, :updated_at, "active_storage_blobs.filename")
    rows = plucked.map { |id, status, updated_at, _filename| [ id, status, updated_at ] }

    path_id, milestones = LearningPath.where(course_id: course.id).pluck(:id, :milestones).first || [ nil, nil ]
    positions = path_id ? StudySession.where(learning_path_id: path_id).pluck(:position) : []
    counts_by_source = Course::Overview.lessons_counts_by_source(milestones || [], positions)
    counts_by_material_id = plucked.to_h do |id, _status, _updated_at, filename|
      name = File.basename(filename.to_s, File.extname(filename.to_s))
      [ id, counts_by_source[Course::Overview.source_key_for(name)] ]
    end

    render json: { signature: Course::Overview.materials_signature_for(rows, counts_by_material_id, today: Current.study_clock.today) }
  end
end
