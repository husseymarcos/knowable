require "test_helper"

class JavascriptPreloadHelperTest < ActionView::TestCase
  include Importmap::ImportmapTagsHelper
  include JavascriptPreloadHelper

  test "preloads the page's controllers, the modules they import, and Stimulus's setup" do
    preloads = preloaded_modules(%(<div data-controller="app-shell focus-block"></div>))

    assert_includes preloads, "controllers/app_shell_controller"
    assert_includes preloads, "ui/shell"
    assert_includes preloads, "sidebar_state"
    assert_includes preloads, "controllers/focus_block_controller"
    assert_includes preloads, "ui/focus_timer"
    assert_includes preloads, "ui/lofi"
    assert_includes preloads, "controllers/index"
    assert_includes preloads, "controllers/application"
    assert_not_includes preloads, "controllers/nova_controller"
  end

  test "leaves out modules the importmap already preloads and dynamic imports" do
    preloads = preloaded_modules(%(<div data-controller="landing"></div>))

    assert_includes preloads, "ui/nova-demos"
    assert_not_includes preloads, "three"
    assert_not_includes preloads, "stimulus.min"
    assert_not_includes preloads, "turbo.min"
  end

  test "ignores controller names without a module" do
    assert_equal preloaded_modules(""), preloaded_modules(%(<div data-controller="missing-thing"></div>))
  end

  test "every controller named in a view has a module, so lazy loading finds it" do
    graph = JavascriptPreloadHelper.module_graph
    names = Rails.root.glob("app/views/**/*.erb").flat_map do |view|
      view.read.scan(/data-controller="([^"<]*)"|controller: "([^"]*)"/).flatten.compact.flat_map(&:split)
    end

    missing = names.uniq.reject { |name| graph.key?(controller_module(name)) }
    assert_empty missing
  end

  private
    def preloaded_modules(html)
      javascript_page_preload_tags(html).scan(/href="([^"]+)"/).flatten.map do |href|
        href.sub(%r{\A/(assets/)?}, "").sub(/(-\h{8})?\.js\z/, "")
      end
    end
end
