# Teaching evals: Nova and lesson generation

Harder, realistic cases for the generation tasks in
`Ai::Teaching` (lesson, nova, feedback), complementing the failure
replays in `eval/failures/`. Each case feeds the production prompts the
same inputs production would — coursework in the `Source:`/`Page:` shape
`Course::Index` builds, the course (or retained lesson) language, and for
Nova/feedback the selected passage, section, or student attempt — and
scores the result twice: deterministic checks (`checks.rb`) for the
properties a regex can prove, and the `expect.md` rubric for judgement
calls a reader or LLM judge must score.

## Running

Offline plumbing (no API calls; also enforced by
`test/eval/teaching_cases_test.rb` in `bin/agent-check`):

    bin/test test/eval/teaching_cases_test.rb

Live model run (needs the `openai` credential; writes output and check
failures to `eval/teaching/runs/`):

    bin/runner eval/teaching/run.rb <case-id>
    bin/runner eval/teaching/run.rb --all

`--probe` runs the same plumbing through the fake adapter without a
live model. Exit 1 means at least one deterministic check failed.

## Cases

| Case | Task | Covers |
| --- | --- | --- |
| `es-thermo-english-notes` | lesson (es) | bilingual, stem |
| `es-retained-after-switch-nova` | nova (es) | bilingual, retain-language, nova-explain |
| `en-faraday-spanish-notes` | lesson (en) | bilingual, stem |
| `messy-ocr-derivatives` | lesson (en) | messy-sources, stem |
| `messy-errata-elasticity` | lesson (en) | messy-sources, stem |
| `calc-integration-by-parts` | lesson (en) | stem |
| `linalg-rank-nullity-proof` | lesson (en) | stem, exercises-transfer |
| `cs-recursion-induction` | lesson (en) | stem, exercises-transfer |
| `physics-kinematics-derivation` | lesson (en) | stem |
| `lesson-exercises-transfer-stats` | lesson (en) | exercises-transfer, stem |
| `nova-misconception-stationary` | nova (en) | nova-explain, stem |
| `nova-revise-equilibrium-es` | nova (es) | bilingual, retain-language, nova-revise |
| `feedback-action-reaction-pair` | feedback (en) | feedback, exercises-transfer |

## Adding a case

Copy the closest case directory and keep: `case.yaml` (task, language,
covers, checks, `must_mention` regexes), `source.txt`, `prompt.md`
(`## ` sections the runner parses), and `expect.md` (Must / Must not,
with numbers recomputed by hand). The offline test requires every
`markers:` string to appear in the fixture, every case to drive the real
prompts with the declared language, and this README to list the case id.
