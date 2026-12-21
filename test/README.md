# Testing conventions

Use named YAML fixtures for shared starting state, with associations expressed by
fixture name. Keep the fixture graph small: records needed for one scenario belong
in that test. Create records explicitly when creation, callbacks, or a state
transition are part of the behavior being exercised.

Put long documents and binary samples in [fixtures/files](fixtures/files), load
them with `file_fixture` / `file_fixture_upload`, and treat checked-in files as
immutable; use temporary copies when a test must change bytes. Keep short
assertion-specific strings and hashes inline. Generate inputs only for exact size
boundaries, malformed structures, or targeted failures the normal samples cannot
represent. [MaterialHelper](test_helpers/material_helper.rb) and
[LessonHelper](test_helpers/lesson_helper.rb) provide the common material and
ready-lesson setup. File provenance is in
[fixtures/files/README.md](fixtures/files/README.md).

Name tests for observable behavior. Keep setup, action, and assertions distinct.
Assert extracted content, page numbers, persisted state, authorization, and job
effects. Parse actual documents when extraction is under test; fake external AI,
billing, and email adapters instead. Use block-scoped stubs or the existing
adapter `with_adapter` methods so failures restore state. Use `travel_to` for
date-sensitive behavior. Keep transactional isolation enabled except for tests
that explicitly exercise concurrent transactions, and isolate temporary files
between workers when a test mutates or cleans the filesystem.

Run affected files with [bin/test](../bin/test) while iterating; it accepts Rails
test paths, line numbers and options. Use [bin/agent-check](../bin/agent-check)
for repository validation. Both isolate the SQLite database, uploaded files and
logs and print the retained run directory. Direct Rails test commands bypass that
isolation, and the default test database is intentionally unmigrated: put ad-hoc
request checks in [bin/test](../bin/test), not `RAILS_ENV=test bin/rails runner`.
Browser/PDF-rendering tests use the macOS execution setup in [AGENTS.md](../AGENTS.md).
