class Summaries::StatusesController < ApplicationController
  # The poller only needs to know when to stop waiting; it never learns the state names.
  def show
    summary = Current.user.summaries.select(:id, :status).find(params[:summary_id])
    render json: { done: !summary.in_flight?, url: summary_url(summary) }
  end
end
