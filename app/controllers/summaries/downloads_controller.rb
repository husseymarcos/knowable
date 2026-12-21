class Summaries::DownloadsController < ApplicationController
  rate_limit to: 5, within: 1.minute,
    by: -> { Current.user&.id || request.remote_ip },
    store: RATE_LIMIT_STORE, only: :show

  def show
    summary = Current.user.summaries.find(params[:summary_id])
    return head :conflict unless summary.ready?

    send_data summary.printable_pdf, filename: "#{summary.title.parameterize.presence || "summary"}.pdf", type: "application/pdf", disposition: "attachment"
  rescue Pdf::Error => error
    Rails.error.report(error)
    redirect_to summary, alert: "PDF download failed. Try again, or use Print to save a PDF."
  end
end
