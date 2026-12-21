class Summaries::SharesController < ApplicationController
  def create
    summary = Current.user.summaries.find(params[:summary_id])
    summary.share!
    redirect_to summary_path(summary), notice: "Anyone with this link can read your document."
  end

  def destroy
    summary = Current.user.summaries.find(params[:summary_id])
    summary.unshare!
    redirect_to summary_path(summary), notice: "Sharing turned off."
  end
end
