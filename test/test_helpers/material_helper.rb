module MaterialHelper
  def create_material_from_fixture(course, fixture, filename: fixture, content_type: nil, status: :pending)
    material = course.materials.new(status: status)
    file_fixture(fixture).open("rb") do |file|
      material.file.attach(io: file, filename: filename, content_type: content_type)
      material.save!
    end
    material
  end

  def create_material(course, filename: "notes.txt", content: nil, status: :pending)
    if content.nil?
      return create_material_from_fixture(course, "notes.txt", filename: filename, content_type: "text/plain", status: status)
    end

    material = course.materials.new(status: status)
    material.file.attach(io: StringIO.new(content), filename: filename, content_type: "text/plain")
    material.save!
    material
  end
end
