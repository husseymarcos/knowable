class SitemapsController < ApplicationController
  skip_before_action :authenticate

  def show
    @urls = PublicSeo.sitemap_urls
  end
end
