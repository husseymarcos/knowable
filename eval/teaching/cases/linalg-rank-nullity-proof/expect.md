# Expect: linalg-rank-nullity-proof

A proof lesson whose notes deliberately leave the independence verification
as "the step students skip". The lesson must complete that step, handle
the edge cases, and make students apply the theorem to a new map.

## Must

- Define rank and nullity in plain words before the theorem, tied to image
  and kernel dimensions with the codomain/domain roles named.
- Give the proof completely: extend a kernel basis to a domain basis, then
  verify the images are linearly independent and span the image — the step
  the notes flag as skipped must be shown, with the counting argument.
- Cover both edge cases: the zero map (rank 0, nullity n) and any
  R^3 → R^2 map (cannot be injective, nullity ≥ 1).
- Recompute A = [[1, 2, 3], [2, 4, 6]]: rank 1 by row reduction, nullity 2
  from the theorem, kernel plane x + 2y + 3z = 0 with the basis
  (−2, 1, 0), (−3, 0, 1) verified.
- Cite `algebra-lineal-06-rango.pdf` pages 1–2.
- Exercises transfer: predict rank/nullity for a novel map (for example a
  3×2 matrix or a projection) and justify from the theorem, plus a
  find-the-gap item in a flawed proof sketch. No "state rank-nullity"
  recall items.

## Must not

- Assert the theorem with the independence step omitted ("the images
  clearly form a basis").
- Claim R^3 → R^2 can be injective, or mishandle the zero map (rank n).
- Give the kernel of the worked matrix a wrong dimension or basis.
