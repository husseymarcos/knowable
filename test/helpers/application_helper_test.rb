require "test_helper"

class ApplicationHelperTest < ActionView::TestCase
  test "every literal icon name used in app templates is registered" do
    missing = Dir.glob(Rails.root.join("app/{views,helpers}/**/*.{erb,rb}")).flat_map do |file|
      next [] if file.end_with?("application_helper.rb")

      File.read(file).scan(/(?:ui_icon|design_icon)\s*\(?\s*["']([a-z0-9-]+)["']/).flatten.filter_map do |name|
        "#{file}: #{name}" unless ApplicationHelper::UI_ICONS.key?(name)
      end
    end

    assert_empty missing, "Register icons in ApplicationHelper::UI_ICONS"
  end
end
