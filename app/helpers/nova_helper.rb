# Nova's illustrations ship as WebP files at several widths, built by bin/build-images from
# the originals in asset-sources/nova. These helpers offer them as a srcset, so the browser
# downloads the smallest file that stays sharp at the size and pixel density it shows.
module NovaHelper
  WIDTHS = [ 128, 256, 400, 800 ].freeze # keep in sync with bin/build-images

  # pose: the file name in asset-sources/nova, such as "curious".
  # size: the width and height attributes, in CSS pixels.
  # sizes: the largest width the stylesheet shows it at, when that differs from size.
  def nova_image_tag(pose, size:, sizes: "#{size}px", **options)
    image_tag nova_variant(pose, size), alt: "", width: size, height: size, decoding: "async",
      srcset: nova_srcset(pose), sizes: sizes, **options
  end

  # Nova without the blue tile, for the places where Nova speaks: cards beside a lesson and the Ask button.
  def nova_character_tag(pose, size:, **options)
    image_tag "nova/#{pose}-character.webp", alt: "", width: size, height: size, decoding: "async", **options
  end

  # Starts downloading an illustration that is the page's largest paint before the stylesheet
  # reaches it. Use with the same pose and sizes as the matching nova_image_tag.
  def nova_preload_tag(pose, sizes:)
    tag.link rel: "preload", as: "image", type: "image/webp", fetchpriority: "high",
      imagesrcset: WIDTHS.map { |width| "#{image_path("nova/#{pose}-#{width}.webp")} #{width}w" }.join(", "),
      imagesizes: sizes
  end

  private
    def nova_srcset(pose)
      WIDTHS.map { |width| [ "nova/#{pose}-#{width}.webp", "#{width}w" ] }
    end

    # The src for browsers that ignore srcset: sharp at twice the displayed size.
    def nova_variant(pose, size)
      "nova/#{pose}-#{WIDTHS.find { |width| width >= size * 2 } || WIDTHS.last}.webp"
    end
end
