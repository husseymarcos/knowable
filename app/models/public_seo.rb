# Single registry for Knowable's indexable public pages, canonical URLs,
# sitemap entries, and JSON-LD structured data.
module PublicSeo
  PRODUCTION_ORIGIN = "https://knowablestudy.com".freeze

  # summary is the line llms.txt gives the page. updated_on is the date the page's facts were
  # last checked; leave it nil on pages that carry no visible date.
  Page = Data.define(:controller, :action, :path, :summary, :updated_on) do
    def initialize(updated_on: nil, **attributes) = super
  end

  STATIC_PAGES = [
    Page.new(controller: "pages", action: "home", path: "/",
      summary: "How Knowable turns coursework into a daily study plan and short lessons"),
    Page.new(controller: "pages", action: "pricing", path: "/pricing",
      summary: "Free and Pro prices and limits"),
    Page.new(controller: "pages", action: "lecture_slides_to_study_plan", path: "/lecture-slides-to-study-plan",
      summary: "How to turn lecture slides and course PDFs into a daily study plan"),
    Page.new(controller: "pages", action: "exam_study_plan_maker", path: "/exam-study-plan-maker",
      summary: "How to build an exam study plan from coursework, and what happens on missed days"),
    Page.new(controller: "pages", action: "compare_gemini_notebook", path: "/compare/gemini-notebook",
      summary: "Knowable compared with Gemini Notebook (formerly NotebookLM) for exam study",
      updated_on: Date.new(2026, 12, 1)),
    Page.new(controller: "pages", action: "compare_studyfetch", path: "/compare/studyfetch",
      summary: "Knowable compared with StudyFetch for studying from lecture slides",
      updated_on: Date.new(2026, 12, 1))
  ].freeze

  DYNAMIC_PAGES = [
    [ "pages", "sample_lesson" ].freeze
  ].freeze

  DESCRIPTION = "Knowable is a web app that turns a university student's own coursework into a daily study plan, short lessons, and practice with Nova.".freeze

  # Other products share the name, so the entity says which one this is.
  DISAMBIGUATION = "The study app at knowablestudy.com. Not Knowable Magazine, the Knowable contract intelligence company, or the Knowable audio courses.".freeze

  ORGANIZATION_ID = "#{PRODUCTION_ORIGIN}/#organization".freeze
  APPLICATION_ID = "#{PRODUCTION_ORIGIN}/#app".freeze

  PLAN_OFFERS = [
    { "@type" => "Offer", "name" => "Free", "price" => "0", "priceCurrency" => "USD" }.freeze,
    {
      "@type" => "Offer",
      "name" => "Pro",
      "price" => Plan::PRO_MONTHLY_PRICE.to_s,
      "priceCurrency" => "USD",
      "priceSpecification" => {
        "@type" => "UnitPriceSpecification",
        "price" => Plan::PRO_MONTHLY_PRICE.to_s,
        "priceCurrency" => "USD",
        "unitCode" => "MON"
      }.freeze
    }.freeze
  ].freeze

  def self.canonical_url(path)
    "#{PRODUCTION_ORIGIN}#{path}"
  end

  def self.indexable?(controller:, action:)
    STATIC_PAGES.any? { |page| page.controller == controller && page.action == action } ||
      DYNAMIC_PAGES.include?([ controller, action ])
  end

  def self.sitemap_urls(sample_lessons: SampleLesson.all)
    static = STATIC_PAGES.map { |page| canonical_url(page.path) }
    samples = sample_lessons.map { |lesson| canonical_url("/samples/lessons/#{lesson.fetch('slug')}") }
    static + samples
  end

  def self.page_for(path)
    STATIC_PAGES.find { |page| page.path == path }
  end

  def self.last_modified(url)
    page_for(url.delete_prefix(PRODUCTION_ORIGIN))&.updated_on
  end

  def self.site_json_ld
    {
      "@context" => "https://schema.org",
      "@graph" => [
        organization.merge("logo" => canonical_url("/logo.png")),
        { "@type" => "WebSite", "name" => "Knowable", "url" => PRODUCTION_ORIGIN, "publisher" => { "@id" => ORGANIZATION_ID } },
        application
      ]
    }
  end

  def self.coursework_page_json_ld(path:, description:, faqs:)
    page = {
      "@type" => "WebPage",
      "url" => canonical_url(path),
      "description" => description,
      "about" => { "@id" => APPLICATION_ID }
    }
    updated_on = page_for(path)&.updated_on
    page["dateModified"] = updated_on.iso8601 if updated_on

    {
      "@context" => "https://schema.org",
      "@graph" => [
        page,
        application,
        {
          "@type" => "FAQPage",
          "mainEntity" => faqs.map do |question, answer|
            {
              "@type" => "Question",
              "name" => question,
              "acceptedAnswer" => {
                "@type" => "Answer",
                "text" => answer
              }
            }
          end
        }
      ]
    }
  end

  def self.learning_resource_json_ld(sample_lesson:, path:)
    duration_minutes = sample_lesson.fetch("duration")[/\d+/]
    payload = {
      "@context" => "https://schema.org",
      "@type" => "LearningResource",
      "name" => sample_lesson.fetch("title"),
      "description" => sample_lesson.fetch("seo_description", sample_lesson.fetch("description")),
      "url" => canonical_url(path),
      "educationalLevel" => "University",
      "learningResourceType" => "Interactive lesson",
      "inLanguage" => "en",
      "isAccessibleForFree" => true,
      "about" => sample_lesson.fetch("subject"),
      "provider" => organization
    }
    payload["timeRequired"] = "PT#{duration_minutes}M" if duration_minutes
    payload
  end

  def self.organization
    { "@type" => "Organization", "@id" => ORGANIZATION_ID, "name" => "Knowable", "url" => PRODUCTION_ORIGIN }
  end
  private_class_method :organization

  def self.application
    {
      "@type" => "SoftwareApplication",
      "@id" => APPLICATION_ID,
      "name" => "Knowable",
      "applicationCategory" => "EducationalApplication",
      "operatingSystem" => "Web",
      "url" => PRODUCTION_ORIGIN,
      "description" => DESCRIPTION,
      "disambiguatingDescription" => DISAMBIGUATION,
      "publisher" => { "@id" => ORGANIZATION_ID },
      "offers" => PLAN_OFFERS
    }
  end
  private_class_method :application
end
