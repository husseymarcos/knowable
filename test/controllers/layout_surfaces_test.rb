require "test_helper"

class LayoutSurfacesTest < ActionDispatch::IntegrationTest
  test "public pages select their shell and load each expected stylesheet once" do
    {
      "/" => :marketing,
      "/login" => :auth,
      "/password_reset/new" => :auth,
      "/pricing" => :marketing,
      "/samples/big-o" => :document,
      "/lecture-slides-to-study-plan" => :marketing,
      "/exam-study-plan-maker" => :marketing,
      "/compare/gemini-notebook" => :marketing,
      "/compare/studyfetch" => :marketing,
      "/privacy" => :marketing,
      "/samples/lessons/big-o" => :app
    }.each do |url, surface|
      get url
      assert_response :success
      assert_surface(surface, sample: url == "/samples/lessons/big-o")
      assert_select "#app[data-controller~='app-shell']", count: surface == :app ? 1 : 0
      assert_select ".design-site-header", count: surface == :document ? 1 : 0
      assert_select ".lp > .lp-header", count: surface == :marketing ? 1 : 0
    end
  end

  test "workspace and onboarding have explicit shells and asset selection" do
    sign_in_as users(:ada)
    [ home_path, courses_path, calendar_path, settings_path, course_path(courses(:physics), tab: "materials") ].each do |url|
      get url
      assert_response :success
      assert_surface(:app)
      assert_select "#app[data-controller~='app-shell']", count: 1
      assert_select ".topbar .course-nav a.course-chip[href=?]", home_path, count: 1
    end

    sign_in_as users(:new_student)
    get onboarding_path
    assert_response :success
    assert_surface(:onboarding)
    assert_select "#app", count: 0
  end

  test "all stylesheets have a loading owner and exports stay independent" do
    assets = Rails.root.join("app/assets/stylesheets")
    owned = LayoutsHelper::DESIGN_STYLESHEETS.values.flatten.uniq + %w[sample-lesson lesson_print summary_print]
    assert_equal assets.glob("**/*.css").map { |path| path.relative_path_from(assets).to_s.delete_suffix(".css") }.sort, owned.sort
    LayoutsHelper::DESIGN_STYLESHEETS.each_value do |styles|
      assert_equal styles.uniq, styles
      assert_empty styles.grep(/print|legacy/)
    end
  end

  private
    def assert_surface(surface, sample: false)
      assert_select "body[data-design=?]", surface.to_s
      expected = LayoutsHelper::DESIGN_STYLESHEETS.fetch(surface)
      expected += [ "sample-lesson" ] if sample
      all_links = css_select("link[rel='stylesheet']").map { |node| node["href"] }
      links = all_links.grep(%r{\A/assets/})
      assert_equal expected.map { |name| ActionController::Base.helpers.asset_path("#{name}.css") }, links
      assert_equal all_links.uniq, all_links
      assert_empty links.grep(/legacy|components-[a-f0-9]|layout-[a-f0-9]|study-[a-f0-9]/)
    end
end
