# Live teaching eval runner. Run from the repo root:
#
#   bin/runner eval/teaching/run.rb <case-id>   # one case, live model
#   bin/runner eval/teaching/run.rb --all       # every case, live model
#   bin/runner eval/teaching/run.rb <case-id> --probe
#                                               # offline plumbing only:
#                                               # contract example via the
#                                               # fake adapter, no API calls
#
# Live runs need the openai credential (bin/rails credentials:edit) and
# write the model output plus deterministic check failures to
# eval/teaching/runs/. Exit 1 when any check fails. The expect.md rubric
# in each case directory is scored by a reader or an LLM judge; this
# runner only proves the properties checks.rb can prove.
require_relative "support"
require_relative "checks"

probe = ARGV.delete("--probe")
all = ARGV.delete("--all")
ids = all ? TeachingEval.cases.map(&:id) : ARGV
abort "Usage: bin/runner eval/teaching/run.rb (<case-id>|--all) [--probe]" if ids.empty?

unless probe
  key = Rails.application.credentials.dig(:openai, :api_key)
  abort "Live eval needs the openai credential; use --probe for an offline plumbing check." if key.blank?
end

stamp = Time.now.utc.strftime("%Y%m%dT%H%M%SZ")
failures_by_case = {}

ids.each do |id|
  entry = TeachingEval.case(id)
  adapter = probe ? TeachingEval::CaptureAdapter.new : nil
  result = if adapter
    Ai::Client.with_adapter(adapter) { TeachingEval.generate(entry) }
  else
    TeachingEval.generate(entry)
  end

  failures = if probe
    probe_failures = []
    expected_line = "Course language: #{entry.language}."
    probe_failures << "instructions missing #{expected_line.inspect}" unless adapter.instructions.include?(expected_line)
    probe_failures << "prompt missing source #{entry.source_name.inspect}" unless adapter.prompt.include?(entry.source_name)
    probe_failures
  else
    TeachingEval::Checks.run(entry, result)
  end

  failures_by_case[id] = failures
  puts "#{failures.empty? ? 'PASS' : 'FAIL'} #{id}"
  failures.each { |failure| puts "  - #{failure}" }

  next if probe

  run_dir = File.join(TeachingEval::ROOT, "runs")
  FileUtils.mkdir_p(run_dir)
  path = File.join(run_dir, "#{stamp}-#{id}.json")
  File.write(path, JSON.pretty_generate({ "case" => id, "checked_at" => stamp, "failures" => failures, "result" => result }))
  puts "  wrote #{path.sub(File.expand_path('..', TeachingEval::ROOT) + '/', '')}"
end

exit(failures_by_case.values.all?(&:empty?) ? 0 : 1)
