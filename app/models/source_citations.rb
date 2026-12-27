# The coursework a generated document cites, as { filename => Material }. The filename
# is the one the prose uses; the material is the one it came from, recorded when the
# document was generated. A filename shared by two materials stays unlinked, because
# the prose cannot say which one it meant.
module SourceCitations
  def self.lookup(course, references, materials: nil)
    return {} if references.empty?

    materials ||= course.materials.where(id: references.map { |reference| reference["material_id"] }).includes(file_attachment: :blob)
    materials_by_id = materials.index_by(&:id)
    entries(references) { |material_id| materials_by_id[material_id] }
  end

  # The same { filename => material_id } the full lookup keys a cache on, resolved
  # with one ids-only query and no attachment/blob preloads. The blob filename is
  # never read here: the recorded filename and the course-scoped id set decide
  # every entry, blank and ambiguous filenames included.
  def self.lookup_ids(course, references)
    return {} if references.empty?

    existing_ids = course.materials.where(id: references.map { |reference| reference["material_id"] }).pluck(:id).to_set
    entries(references) { |material_id| existing_ids.include?(material_id) ? material_id : nil }
  end

  # Shared filter/group logic for both paths: the block yields the value for a
  # material id (a Material on the full path, its id on the narrow path) or nil
  # when the material is gone or belongs to another course. Blank filenames and
  # missing materials drop out before grouping, so a filename left with one
  # surviving match stays linked and a shared filename stays unlinked.
  def self.entries(references)
    entries = references.filter_map do |reference|
      filename = reference["filename"].to_s
      value = yield(reference["material_id"])
      [ filename, value ] if filename.present? && value
    end.group_by(&:first).select { |_, matches| matches.one? }.transform_values { |matches| matches.first.last }
    # Sort by filename so the reader cache key is order-independent:
    # expand_cache_key joins hash entries in insertion order and does not
    # sort them the way Hash#to_param does.
    entries.sort_by { |filename, _| filename }.to_h
  end
end
