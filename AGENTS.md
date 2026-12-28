# Agent instructions

Run `bin/agent-check` before finishing. Use `bin/test` for focused Rails tests and
`bin/runner` for ad-hoc scripts or benchmarks; all isolate test state. To look at
a page, run `bin/preview`: it prepares the database, starts the server and prints a
sign-in link (a fresh preview sign-in redirects to `/onboarding`, not `/home`); do
not run `bin/rails server` by hand.
Navigation is checked by `bin/check-local-references`.

## Judgment calls not in checks

- Merge pull requests with **Squash and merge**.
- On macOS, run Chrome/Ferrum tests and PDF generation outside the command
  sandbox. If Chrome aborts at `_RegisterApplication`, stop retrying and report
  the environment limit.
