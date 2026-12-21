class SharesController < ApplicationController
  skip_before_action :authenticate

  def show
    @summary = Summary.shared.ready.find_by!(share_token: params[:token])
  end
end
