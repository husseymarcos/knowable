require "test_helper"

class NovaHelperTest < ActionView::TestCase
  test "every pose ships each width the srcset offers" do
    poses = Dir.glob(Rails.root.join("asset-sources/nova/*.png")).map { |path| File.basename(path, ".png") }
    assert_not_empty poses

    poses.product(NovaHelper::WIDTHS, [ "", "-pixel" ]).each do |pose, width, variant|
      file = "#{pose}#{variant}-#{width}.webp"
      assert Rails.root.join("app/assets/images/nova", file).exist?, "Run bin/build-images: #{file} is missing"
    end
  end

  test "nova_image_tag offers every width and falls back to one sharp at twice the size" do
    image = Nokogiri::HTML.fragment(nova_image_tag("curious", size: 76, class: "desk-nova")).at_css("img.desk-nova")

    assert_match %r{/nova/curious-256\b.*\.webp\z}, image["src"]
    assert_equal NovaHelper::WIDTHS.map { |width| "#{width}w" }, image["srcset"].split(", ").map { |entry| entry.split.last }
    assert_equal "76px", image["sizes"]
    assert_equal [ "76", "76", "" ], %w[width height alt].map { |name| image[name] }
  end

  test "pixelated Nova uses the pixel-sharp files" do
    image = Nokogiri::HTML.fragment(nova_image_tag("puzzle", size: 112, pixelated: true)).at_css("img")

    assert image["srcset"].split(", ").all? { |entry| entry.include?("/nova/puzzle-pixel-") }
  end

  test "nova_preload_tag preloads the same srcset" do
    link = Nokogiri::HTML.fragment(nova_preload_tag("curious", sizes: "400px")).at_css("link[rel=preload][as=image]")

    assert_equal "400px", link["imagesizes"]
    assert_equal NovaHelper::WIDTHS.size, link["imagesrcset"].split(", ").size
    assert_equal "high", link["fetchpriority"]
  end
end
