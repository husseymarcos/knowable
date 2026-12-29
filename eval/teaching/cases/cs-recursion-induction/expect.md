# Expect: cs-recursion-induction

Code + proof lesson. The code from the notes must survive into the lesson
exactly, the trace must unwind correctly, and the induction must match the
code's structure (base case at n = 0, smaller recursive input).

## Must

- Present `sum_to` verbatim from `cs-05-recursion.pdf` (base case `n == 0`
  returning 0) and trace sum_to(3) step by step to 6, naming the unwind.
- Prove correctness by induction: base case n = 0, inductive step using
  the hypothesis on n, explicitly noting the recursive call is on a
  strictly smaller input.
- Teach the broken variant honestly: correct for n ≥ 1 but sum_to(0)
  recurses forever because the base case misses the smallest promised
  input. Name the failure mode (RecursionError / non-termination).
- Cite `cs-05-recursion.pdf` pages 1–2 next to the code and the proof.
- Exercises transfer: trace a new call, adapt the proof to a changed
  function, and diagnose why a given base case is insufficient. No
  "what is recursion" recall items.

## Must not

- Alter the code's base case to `n == 1` in the main example, or present
  the broken variant as correct.
- Claim the trace of sum_to(3) is anything other than 6 (3+2+1+0).
- Prove by induction on a different claim (for example starting at n = 1
  while ignoring n = 0).
