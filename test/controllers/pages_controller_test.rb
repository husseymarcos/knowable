require "test_helper"

class PagesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:ada)
    sign_in_as @user
  end

  test "signed-in visitors are redirected from the landing page to home" do
    get root_path

    assert_redirected_to home_path
  end

  test "the landing answers each question with a demo that leads to its sample lesson" do
    delete session_path
    get root_path

    assert_response :success
    asked = css_select("[data-demo-pick]").map { |button| button["data-demo-pick"] }
    assert_equal asked, css_select("[data-demo]").map { |demo| demo["data-demo"] }
    assert_select "[data-demo]:not([hidden])", count: 1
    %w[big-o force-diagrams chain-rule].each do |topic|
      assert_select "[data-demo] a[href=?]", sample_lesson_path(topic:), count: 1
    end
  end

  test "every in-page link on the landing has a destination" do
    delete session_path
    get root_path

    css_select("a[href^='#']").each { |link| assert_select link["href"] }
  end

  # The pricing card and the landing preview are two renderings of one promise. Reading the
  # inclusions out of both pages keeps a limit or a feature from being edited in one place only.
  def with_annual_variant(value)
    base = Rails.application.credentials.lemon_squeezy
    overridden = ActiveSupport::OrderedOptions.new.update(base.to_h.merge(annual_variant_id: value))
    Rails.application.credentials.stub(:lemon_squeezy, -> { overridden }) { yield }
  end

  test "pricing offers the annual upgrade only when it is configured" do
    with_annual_variant("1909129") do
      get pricing_path

      assert_select ".lp-pricing-toggle[hidden] [data-lp-billing='annual']", count: 1
      assert_select "form[action=?]:not([hidden]) button", billing_checkout_path(interval: "year")
      assert_select "form[action=?]:not([hidden]) button", billing_checkout_path(interval: "month")
    end

    with_annual_variant(nil) do
      get pricing_path

      assert_response :success
      assert_select ".lp-pricing-toggle", count: 0
      assert_select "form[action=?] button", billing_checkout_path(interval: "year"), count: 0
      assert_select "form[action=?] button", billing_checkout_path(interval: "month")
    end
  end

  test "pricing gives visitors signup actions and public navigation" do
    delete session_path
    get pricing_path

    assert_response :success
    assert_select "body[data-design='marketing']"
    assert_select ".lp-header .lp-nav a[href=?][aria-current='page']", pricing_path
    assert_select ".lp-header a[href=?]", login_path
    assert_select ".lp-pricing-plans a[href=?]", signup_path, count: 2
    assert_select ".lp-pricing-plans form", count: 0
    assert_select ".lp-plan-head span", text: "Your current plan", count: 0
    assert_select ".lp-closing a[href=?]", signup_path, text: "Start my study plan"
  end

  test "pro users manage billing rather than starting another checkout" do
    subscription_for(@user, status: :canceled, ends_at: 20.days.from_now)
    get pricing_path

    assert_response :success
    assert_select "[data-plan-tier='pro'] .lp-lime", text: "Your current plan"
    assert_select "[data-plan-tier='pro'] form[action=?]", billing_portal_path
    assert_select "form[action*='/billing/checkout']", count: 0
  end

  test "pricing CSP permits checkout submissions and uses local fonts" do
    get pricing_path

    directives = response.headers.fetch("Content-Security-Policy").split(";").to_h do |directive|
      name, *sources = directive.split
      [name, sources]
    end
    assert_includes directives.fetch("form-action"), "https://shop.knowablestudy.com"
    assert_not_includes directives.fetch("style-src"), "https://fonts.googleapis.com"
    assert_not_includes directives.fetch("font-src"), "https://fonts.gstatic.com"
  end
end
