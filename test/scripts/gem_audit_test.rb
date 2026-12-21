require "test_helper"
require "bundler/audit/cli"
require_relative "../../lib/checks/gem_audit"

Bundler::Audit::CLI.prepend(Checks::GemAudit)

class GemAuditTest < ActiveSupport::TestCase
  test "default check refreshes once and reports revision and freshness without corrupting JSON" do
    database = refreshed_database
    stdout, stderr, status, scans = audit(database: database, args: [ "--format", "json" ])

    assert_equal 0, status
    assert_equal 1, scans
    assert_empty JSON.parse(stdout).fetch("results")
    assert_includes stderr, "revision=abc123"
    assert_includes stderr, "committed_at=2026-11-01T12:00:00Z"
    assert_match(/refreshed_at=\d{4}-\d{2}-\d{2}T/, stderr)
    database.verify
  end

  test "explicit update uses the requested database and does not refresh twice" do
    database = refreshed_database
    _, stderr, status, scans = audit(database: database, args: [ "check", "--update", "--database", "custom-advisories" ])

    assert_equal 0, status
    assert_equal 1, scans
    assert_includes stderr, "RUN Advisory database refresh: custom-advisories"
    database.verify
  end

  test "missing database is downloaded before scanning" do
    database = refreshed_database(update: false)
    _, stderr, status, scans = audit(database: database, exists: false)

    assert_equal 0, status
    assert_equal 1, scans
    assert_includes stderr, "PASS Advisory database refresh"
    database.verify
  end

  test "failed refresh has a distinct exit status and never scans cached advisories" do
    database = Object.new
    database.define_singleton_method(:update!) { |**| raise Bundler::Audit::Database::UpdateFailed, "network unavailable" }
    _, stderr, status, scans = audit(database: database)

    assert_equal 2, status
    assert_equal 0, scans
    assert_includes stderr, "FAIL Advisory database refresh: network unavailable"
    assert_includes stderr, "scan not run"
  end

  test "non Git databases fail instead of silently skipping the refresh" do
    database = Minitest::Mock.new
    database.expect(:update!, nil, quiet: true)
    _, stderr, status, scans = audit(database: database)

    assert_equal 2, status
    assert_equal 0, scans
    assert_includes stderr, "database is not a Git checkout"
    database.verify
  end

  test "download failure never starts the scan" do
    _, stderr, status, scans = audit(exists: false, download_error: true)

    assert_equal 2, status
    assert_equal 0, scans
    assert_includes stderr, "download unavailable"
  end

  test "a refreshed database without a revision cannot report a successful scan" do
    database = Minitest::Mock.new
    database.expect(:update!, true, quiet: true)
    database.expect(:commit_id, nil)
    _, stderr, status, scans = audit(database: database)

    assert_equal 2, status
    assert_equal 0, scans
    assert_includes stderr, "database revision is unavailable"
    database.verify
  end

  test "vulnerability findings retain the upstream failure status after a successful refresh" do
    report = Bundler::Audit::Report.new([ Bundler::Audit::Results::InsecureSource.new("http://example.com") ])
    database = refreshed_database
    stdout, stderr, status, scans = audit(database: database, report: report, args: [ "check", "--format", "json" ])

    assert_equal 1, status
    assert_equal 1, scans
    assert_equal 1, JSON.parse(stdout).fetch("results").size
    assert_includes stderr, "PASS Advisory database refresh"
    database.verify
  end

  private
    def refreshed_database(update: true)
      database = Minitest::Mock.new
      database.expect(:update!, true, quiet: true) if update
      database.expect(:commit_id, "abc123")
      database.expect(:last_updated_at, Time.utc(2026, 11, 1, 12))
      database
    end

    def audit(database: nil, exists: true, download_error: false, args: [], report: Bundler::Audit::Report.new)
      scans = 0
      database_exists = exists
      scanner = Object.new
      scanner.define_singleton_method(:report) { |**| report }
      new_scanner = ->(*) { scans += 1; scanner }
      download = ->(**) do
        raise Bundler::Audit::Database::DownloadFailed, "download unavailable" if download_error
        database_exists = true
        database
      end
      status = 0
      stdout, stderr = capture_io do
        Bundler::Audit::Database.stub(:exists?, ->(*) { database_exists }) do
          Bundler::Audit::Database.stub(:new, database) do
            Bundler::Audit::Database.stub(:download, download) do
              Bundler::Audit::Scanner.stub(:new, new_scanner) do
                begin
                  Bundler::Audit::CLI.start(args)
                rescue SystemExit => error
                  status = error.status
                end
              end
            end
          end
        end
      end
      [ stdout, stderr, status, scans ]
    end
end
