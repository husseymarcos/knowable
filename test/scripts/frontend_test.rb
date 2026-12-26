require "test_helper"
require_relative "../../lib/checks/frontend"

class FrontendTest < ActiveSupport::TestCase
  test "cached CSS is checked again after edits and moves into a themed directory" do
    Dir.mktmpdir do |root|
      styles = Pathname(root).join("app/assets/stylesheets")
      styles.join("components").mkpath
      file = styles.join("base.css")
      file.write("body { color: black }")
      assert_empty Checks::Frontend.new(root).check
      Crass.stub(:parse, ->(*) { flunk "parsed unchanged CSS" }) do
        assert_empty Checks::Frontend.new(root).check
      end

      file.write("body {")
      2.times { assert_match(/unclosed CSS delimiter/, Checks::Frontend.new(root).check.join) }
      file.write("body { color: black }")
      file.rename(styles.join("components/card.css"))
      assert_match(/sets dark text/, Checks::Frontend.new(root).check.join)
    end
  end

  test "layout scripts are checked even when all CSS is cached" do
    Dir.mktmpdir do |root|
      file = Pathname(root).join("app/views/layouts/application.html.erb")
      file.dirname.mkpath
      assert_empty Checks::Frontend.new(root).check
      file.write("<script>alert(1)</script>")
      assert_match(/inline browser behavior/, Checks::Frontend.new(root).check.join)
    end
  end
end
