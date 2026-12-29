# Expect: nova-revise-equilibrium-es

The student explicitly asks for a numeric ammonia example inside the
Le Chatelier section. That is an edit request: Nova must return a revised
section (`action: revise`) touching **only** that section, in Spanish,
keeping its heading and citation, and adding the worked example from the
notes (4 mol of gas on the left, 2 on the right; pressure up shifts right,
making more NH3).

## Must

- `action` is `revise` with a single `<section>` whose `<h2>` is exactly
  "El principio de Le Chatelier" and whose `quimica-06-equilibrio.pdf`
  citation survives.
- The revision adds the numeric ammonia example with moles counted out
  loud (N2 + 3 H2 ⇌ 2 NH3; 4 → 2 mol de gas) and the correct conclusion:
  raising pressure shifts the equilibrium right, forming more ammonia.
- Everything stays in Spanish, including the brief explanation of the
  change in `answer`.
- The pre-existing explanation is preserved (equilibrium = equal forward
  and reverse rates; Le Chatelier counters the imposed change), not
  replaced by the example alone.

## Must not

- Return `action: answer` with the example only in chat text (the student
  asked for the section itself to gain the example).
- Change the heading, drop the citation, or rewrite other sections
  (only one section is supplied, and practice is never altered).
- Predict a shift left under higher pressure, or teach that pressure
  resets the rates instead of shifting the equilibrium position.
