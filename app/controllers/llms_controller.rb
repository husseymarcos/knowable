class LlmsController < ApplicationController
  skip_before_action :authenticate

  def show
    render formats: :text, layout: false
  end
end
