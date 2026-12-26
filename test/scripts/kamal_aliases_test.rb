require "test_helper"
require "shellwords"

class KamalAliasesTest < ActiveSupport::TestCase
  test "failed_jobs lists each failure newest first without booting Rails" do
    kamal_alias = YAML.load(ERB.new(Rails.root.join("config/deploy.yml").read).result).dig("aliases", "failed_jobs")
    # Kamal splits the alias once, then the server's shell splits the command again.
    *options, command = Shellwords.split(kamal_alias)
    program, *arguments, database_path, sql = Shellwords.split(command)

    assert_equal %w[app exec --roles=web --reuse], options
    assert_equal "sqlite3", program
    assert_includes arguments, "-readonly"
    assert_equal "storage/production_queue.sqlite3", database_path
    assert_equal [
      [ "2026-12-05 03:16:11", "GenerateJob", "JSON::ParserError", "x" * 300, "app/models/ai/client.rb:14" ],
      [ "2026-12-05 03:14:45", "GenerateJob", "RuntimeError", "it's \"quoted\"", nil ]
    ], queue_database.execute(sql)
  end

  private
    def queue_database
      SQLite3::Database.new(":memory:").tap do |database|
        database.execute_batch(<<~SQL)
          CREATE TABLE solid_queue_jobs (id INTEGER PRIMARY KEY, class_name TEXT);
          CREATE TABLE solid_queue_failed_executions (id INTEGER PRIMARY KEY, job_id INTEGER, error TEXT, created_at TEXT);
          INSERT INTO solid_queue_jobs VALUES (1, 'GenerateJob'), (2, 'GenerateJob');
        SQL
        failures = [
          [ 1, "2026-12-05 03:14:45", { exception_class: "RuntimeError", message: "it's \"quoted\"", backtrace: nil } ],
          [ 2, "2026-12-05 03:16:11", { exception_class: "JSON::ParserError", message: "x" * 400, backtrace: [ "app/models/ai/client.rb:14", "b" ] } ]
        ]
        failures.each do |job_id, created_at, error|
          database.execute("INSERT INTO solid_queue_failed_executions (job_id, created_at, error) VALUES (?, ?, ?)", [ job_id, created_at, JSON.generate(error) ])
        end
      end
    end
end
