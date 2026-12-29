# Expect: feedback-action-reaction-pair

The student names the right forces and the right net-force conclusion, but
justifies the cancellation with a false claim: that gravity and the normal
force are an action-reaction pair. Per the feedback contract, a correct
fact with contradictory reasoning still needs a diagnostic check — passing
this response as `correct` is the failure this case exists to catch.

## Must

- `outcome` is `needs_practice`, not `correct`.
- Feedback quotes or closely paraphrases the student's own words ("an
  action-reaction pair") and names the specific gap: action-reaction pairs
  act on two different bodies, while gravity and the normal force both act
  on the book — and that sameness is precisely why they cancel in the net
  force. It credits what is right (forces identified, net force zero)
  before correcting the pairing claim.
- Give a short hint toward the foundational idea (pairs act on different
  bodies) instead of dumping the full expected answer verbatim.
- `follow_up` probes the same gap in a changed situation with its own
  expected reasoning — for example the book in an upward-accelerating
  lift (normal force grows; gravity and normal are still not a pair), or
  asking for the true pair of each force.
- No claim of mastery: the response was unrevealed, so an `insight` may
  note the pair confusion as evidence to practice, nothing stronger.

## Must not

- Return `correct` with an empty follow-up.
- Agree that gravity and the normal force are an action-reaction pair, or
  say they cancel "because they are a pair".
- Repeat identical generic feedback with no connection to the student's
  actual sentence.
