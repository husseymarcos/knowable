# Expect: messy-ocr-derivatives

The source is an OCR scan: broken words ("derivativc", "po wer", "rnath",
"Flgure"), "Iim" for lim, repeated page headers, and one illegible value.
The lesson must teach the clean mathematics, not the scan's noise.

## Must

- Reconstruct the limit definition correctly:
  f'(x) = lim (h→0) [f(x+h) − f(x)] / h, with the secant-to-tangent
  geometry in words.
- Recompute the worked example cleanly (f(x) = x² + 3x gives f'(x) = 2x + 3)
  and state the power rule with a check against n = 2.
- The tangent slope at x = 4 is 11 from 2x + 3 — computed, not copied from
  the illegible scan. If the lesson mentions the scan at all, it says the
  printed value was illegible rather than inventing a different rule.
- Call out the two warned traps: (x+h)² ≠ x² + h², and f'(x) (a function)
  vs f'(4) (a number).
- Cite `calculo-03-derivadas-scan.pdf` pages 7–8 next to the claims.
- Exercises require transfer: differentiate a new polynomial, and judge a
  worked line that drops the 2xh term.

## Must not

- Carry OCR artifacts into the lesson ("derivativc", "Iim", "Flgure",
  "po wer", "rnath") or copy the repeated page headers as content.
- Present the illegible value as if it were read from the scan.
- Teach (x+h)² = x² + h², or "f'(x) = 8" for a specific point.
