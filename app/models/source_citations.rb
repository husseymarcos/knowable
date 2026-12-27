# The coursework a generated document cites, as { filename => Material }. The filename
# is the one the prose uses; the material is the one it came from, recorded when the
# document was generated. A filename shared by two materials stays unlinked, because
# the prose cannot say which one it meant.
module SourceCitations
  def self.lookup(course, references, materials: nil)
    materials ||= course.materials.where(id: references.map { |reference| reference["material_id"] }).includes(file_attachment: :blob)
    materials = materials.index_by(&:id)
    references.filter_map do |reference|
      filename = reference["filename"].to_s
      material = materials[reference["material_id"]]
      [ filename, material ] if filename.present? && material
    end.group_by(&:first).select { |_, matches| matches.one? }.transform_values { |matches| matches.first.last }
  end
end
