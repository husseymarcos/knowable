require "test_helper"
require "tmpdir"
require_relative "../../../lib/checks/frontend"

class Checks::FrontendTest < ActiveSupport::TestCase
  test "parses declarations inside nested scopes and media rules" do
    with_css("@scope (body[data-design]) { @media (width > 640px) { .calendar { color red; } } }") do |check, path|
      check.check_css(path)
      assert check.errors.any? { |error| error.include?("invalid CSS") }
    end
  end

  test "accepts custom properties functions keyframes and font declarations" do
    with_css("@font-face { font-family: Local; src: url(font.woff2); } @keyframes pulse { to { opacity: 1; } } @scope (body) { .nova { --width: 54px; width: calc(var(--width) + 1px); } }") do |check, path|
      check.check_css(path)
      assert_empty check.errors
    end
  end

  test "rejects unclosed delimiters and stylesheet imports" do
    with_css('@import "other.css"; .calendar { color: red;') do |check, path|
      check.check_css(path)
      assert check.errors.any? { |error| error.include?("unclosed") }
      assert check.errors.any? { |error| error.include?("@import") }
    end
  end

  test "rejects fixed dark text and light surfaces that vanish in the other theme" do
    css = <<~CSS
      .reader { color: #1f1f1f; }
      @scope (body) { .panel { background: white; } }
      .badge { background: #c8f133; color: #2b360a; }
      .reader-token { color: var(--color-ink); background: var(--color-surface); }
      .label { color: #111; background: var(--color-surface); }
      .card { background: white; color: inherit; }
      @media print { .page { background: #fff; } }
      @media screen, print { .sheet { background: #fff; } }
    CSS
    with_css(css) do |check, path|
      check.check_theme_colors(path)
      assert_equal 5, check.errors.size
      assert check.errors.any? { |error| error.include?(".label sets dark text #111") }
      assert check.errors.any? { |error| error.include?(".card sets a light surface white") }
      assert check.errors.any? { |error| error.include?(".sheet sets a light surface #fff") }
      assert check.errors.any? { |error| error.include?(".reader sets dark text #1f1f1f") }
      assert check.errors.any? { |error| error.include?(".panel sets a light surface white") }
    end
  end

  test "enforces stylesheet ownership and external layout behavior" do
    Dir.mktmpdir("frontend-check") do |directory|
      root = Pathname(directory)
      root.join("app/assets/stylesheets").mkpath
      root.join("app/views/layouts").mkpath
      root.join("app/assets/stylesheets/misc.css").write(".calendar { color: red; }")
      root.join("app/views/layouts/_workspace.html.erb").write("<script>restoreSidebar()</script>")
      errors = Checks::Frontend.new(root).check
      assert errors.any? { |error| error.include?("components/ or features/") }
      assert errors.any? { |error| error.include?("inline browser behavior") }
    end
  end

  private
    def with_css(source)
      Dir.mktmpdir("css-check") do |directory|
        path = Pathname(directory).join("example.css")
        path.write(source)
        yield Checks::Frontend.new(directory), path
      end
    end
end
