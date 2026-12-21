class Summaries::RetriesController < ApplicationController
  def create
    summary = Current.user.summaries.find(params[:summary_id])

    if summary.retry_later
      redirect_to home_path, notice: "Trying that document again."
    else
      redirect_to home_path, alert: "That document no longer needs attention."
    end
  end
end
