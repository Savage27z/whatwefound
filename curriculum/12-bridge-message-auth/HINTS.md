# Hints — Exercise 12

Escalating. Each one narrows the search space without naming the mechanism, the function, or the bug class. Stop as soon as you have a testable hypothesis — a solver who uses hint 1 only is a Level 2 result.

## Hint 1 — where the value lives

Authentication here is 'prove my message is inside a root that the bridge accepted'. List every root the bridge considers acceptable before any real activity happens, and ask how a caller could satisfy a proof against it.

## Hint 2 — what to compare

Try the degenerate inputs: empty proof, zero root, empty message list. One of them does not fail in the way a security check should.

## Hint 3 — the shape of the mistake

The message body is fully attacker-controlled once the root check passes. Compare the fields of a historical message with the fields you are allowed to change — one of them is the payout address.

## What none of these hints tell you

The vulnerable function, the wrong variable, and the class name. If you find yourself guessing between "a missing check" and "an ordering problem", that is the intended difficulty: the fork is the oracle. Try the two candidate hypotheses as tests and let the state decide.
