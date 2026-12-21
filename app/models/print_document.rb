# The printable form of a study summary: its markup, its print stylesheet and the
# page furniture the PDF draws. Rendering stays in the Pdf adapter, so this is a
# value tests can assert without a browser.
module PrintDocument
  STYLESHEET = Rails.root.join("app/assets/stylesheets/summary_print.css")
  FOOTER_TEMPLATE = '<div style="width:100%;text-align:center;font-size:9px;color:#71717a"><span class="pageNumber"></span> / <span class="totalPages"></span></div>'

  def self.html(summary)
    ApplicationController.render(template: "summaries/pdf", layout: false, locals: { summary:, stylesheet: STYLESHEET.read })
  end

  def self.pdf(summary)
    Pdf.render(html(summary), footer_template: FOOTER_TEMPLATE)
  end
end
