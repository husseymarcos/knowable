namespace :summaries do
  desc "Regenerate launch summaries stored in the old JSON format as HTML study notes"
  task regenerate_html: :environment do
    Summary.ready.find_each do |summary|
      next if summary.content["html"].is_a?(String)

      Summary.transaction do
        summary.update!(status: :pending, content: {}, error_message: nil)
        GenerateJob.perform_later(summary)
      end
    end
  end
end
