require "time"

module Checks
  module GemAudit
    REFRESH_FAILURE = 2

    def check(dir = Dir.pwd)
      refresh_advisories!
      # The prerequisite already refreshed, including when --update was supplied.
      self.options = options.merge("update" => false)
      super
    end

    private
      def refresh_advisories!
        path = options[:database]
        warn "RUN Advisory database refresh: #{path}"
        database = if Bundler::Audit::Database.exists?(path)
          existing = Bundler::Audit::Database.new(path)
          unless existing.update!(quiet: true)
            raise Bundler::Audit::Database::UpdateFailed, "database is not a Git checkout"
          end
          existing
        else
          Bundler::Audit::Database.download(path: path, quiet: true)
        end

        revision = database.commit_id
        unless revision && !revision.empty?
          raise Bundler::Audit::Database::UpdateFailed, "database revision is unavailable"
        end

        warn "PASS Advisory database refresh: revision=#{revision}; " \
          "committed_at=#{database.last_updated_at.utc.iso8601}; refreshed_at=#{Time.now.utc.iso8601}"
      rescue Bundler::Audit::Database::DownloadFailed, Bundler::Audit::Database::UpdateFailed, SystemCallError, ArgumentError => error
        warn "FAIL Advisory database refresh: #{error.message}; scan not run (exit #{REFRESH_FAILURE})"
        exit REFRESH_FAILURE
      end
  end
end
