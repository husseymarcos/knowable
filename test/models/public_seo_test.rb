require "test_helper"

class PublicSeoTest < ActiveSupport::TestCase
  test "indexable? matches the registered static and dynamic public pages" do
    PublicSeo::STATIC_PAGES.each do |page|
      assert PublicSeo.indexable?(controller: page.controller, action: page.action)
    end
    assert PublicSeo.indexable?(controller: "pages", action: "sample_lesson")

    assert_not PublicSeo.indexable?(controller: "pages", action: "privacy")
    assert_not PublicSeo.indexable?(controller: "home", action: "show")
    assert_not PublicSeo.indexable?(controller: "shares", action: "show")
  end

  test "learning_resource_json_ld includes canonical URL, provider, and ISO duration" do
    payload = PublicSeo.learning_resource_json_ld(
      sample_lesson: {
        "title" => "Big-O",
        "description" => "Growth rates.",
        "seo_description" => "Learn Big-O.",
        "subject" => "Computer Science",
        "duration" => "8 min"
      },
      path: "/samples/lessons/big-o"
    )

    assert_equal "LearningResource", payload.fetch("@type")
    assert_equal "https://knowablestudy.com/samples/lessons/big-o", payload.fetch("url")
    assert_equal "PT8M", payload.fetch("timeRequired")
    assert_equal PublicSeo::PRODUCTION_ORIGIN, payload.dig("provider", "url")
  end
end
