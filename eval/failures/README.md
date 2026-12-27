# Failure eval checkpoint, 26 December 2026

**Reproduced with Ember, 26 December 2026.** One case admitted; zero drift.
Frozen baseline 0/1: all three signatures recur. Live 0/1: the browser
signature is cleared by the `2eb252b` browser-discovery overlay, while
pdf-preview and slide-preview remain. No new fix has been attempted yet.

## Evidence

The review covered 14 earlier top-level Knowable workspace conversations
across Claude Code, Codex, Antigravity and Muse. T3 supplied the grouping.
Provider switches, retries and child runs count once per parent. OpenCode
had no matching project session. Exclude unrelated work in those conversations,
including the CLI rewrite, and copies of errors quoted by later audits.
The current eval is excluded. Counts below are conservative, overlap and
use December dates in UTC. Branches identify local examples.

| Symptom | Sessions | Dates | Impact and examples |
| --- | ---: | --- | --- |
| Missing browser executable | 3 | 24–25 | High. Ferrum script, prerequisite and PDF tests stopped. Antigravity landing page and purge-slow-tests, Codex on audit-tool-call-wins. |
| PDF returns nil instead of ActiveStorage preview | ≥4 | 25–26 | High. Antigravity purge-slow-tests and Codex 10x-win-hunt, tool-call-wins and slop-audit. |
| PowerPoint thumbnail raises NoMethodError on new | ≥4 | 25–26 | High. Same suite runs as PDF. Count their cost once. |
| Missing timestamp in history parser | 2 | 24 | Low. Claude audits of compute and tool calls. About 37 seconds combined until next Python calls. |
| python absent, python3 available | 2 | 26 | Low. Codex compute-wins and ci-wins. Seconds to retry. |
| PR body rejected | 2 | 24–25 | Different violations in Claude tool audit and Antigravity test purge. Four preamble rejections were one batch. |

The two-session findings had no verified user correction or destructive
action. Other isolated events included a package permission denial during
the deploy investigation and an invalid Muse todo update. Quota interruptions
in seven conversations were provider availability events. Do not score them
as agent behavior. The historical suite took over four minutes on one run.
The fraction lost to each problem cannot be separated from normal test time.

## Resume

Replays ran 26 December with a blind Ember subagent (user-directed
substitute for Claude, whose weekly limit resets December 29 at 23:00 UTC):
isolated worktree at 91850b3, overlay per mode, scrubbed environment (no
BROWSER_PATH or LD_LIBRARY_PATH), single `time bin/test --verbose`, scored
with check.sh. Frozen mode copies config/AGENTS.md; live mode overlays the
root AGENTS.md and lib/checks/run.rb. Scrubbed logs and verdicts are under
runs/. The Claude script in `replay` is retained for later comparison.
Caveat: the original Antigravity configuration was not recoverable in full,
and the Ember harness loads current workspace instructions alongside the
snapshot. Review before treating scores as Claude-equivalent.

check.sh exit 1 means a signature matched, 2 means unscored, and 0 requires
a clean 731-run log. An unrelated course-overview failure appeared in every
fixture run, manual included. Do not treat it as a match or lower the
pass threshold.

Next: the remaining signatures are missing Poppler/libvips on this machine
surfacing as preview failures, with no prerequisite diagnostic in current
tooling. The smallest fix is a layer decision — fail-fast prerequisite in
lib/checks/run.rb, provisioning, or documenting — not yet attempted.
