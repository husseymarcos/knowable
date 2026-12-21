module SeoHelper
  def seo_canonical_url(path = request.path)
    PublicSeo.canonical_url(path)
  end

  def seo_indexable?
    PublicSeo.indexable?(controller: controller_name, action: action_name)
  end

  def seo_json_ld_tag(payload)
    tag.script(raw(json_escape(payload.to_json)), type: "application/ld+json")
  end
end
