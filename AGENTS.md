# Agent instructions

Run `bin/agent-check` before finishing. Use `bin/test` for focused Rails tests and
`bin/runner` for ad-hoc scripts or benchmarks; all isolate test state. To look at
a page, run `bin/preview`: it prepares the database, starts the server and prints a
sign-in link; do not run `bin/rails server` by hand. Open that link with `orlok`
if it is installed, not Playwright, and run `orlok close` when done. For phone
layouts use `--size 360x740`; `--phone` gets the unsupported browser page.
Navigation is checked by `bin/check-local-references`.

## Judgment calls not in checks

- Merge pull requests with **Squash and merge**.
- On macOS, run Chrome/Ferrum tests and PDF generation outside the command
  sandbox. If Chrome aborts at `_RegisterApplication`, stop retrying and report
  the environment limit.
