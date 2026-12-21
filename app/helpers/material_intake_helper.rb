# The data attributes the file picker reads. They live here so the four upload entry points
# cannot spell the same rule four ways — and so there is exactly one place to look when the rule
# changes, since the picker reads one JSON value rather than a set of parallel attributes.
module MaterialIntakeHelper
  def material_intake_picker_data(course)
    { course_file_picker_rule_value: Material::Intake.picker_payload(course).to_json }
  end
end
