# Hints — Exercise 03

Escalating. Each one narrows the search space without naming the mechanism, the function, or the bug class. Stop as soon as you have a testable hypothesis — a solver who uses hint 1 only is a Level 2 result.

## Hint 1 — where the value lives

A signature is only as strong as the bookkeeping around it. For the relay function, list every piece of state it writes, then ask which piece would have to exist for the same 65 bytes to fail on the second use.

## Hint 2 — what to compare

The signed payload includes a time bound. Check how that bound is compared, and whether the comparison can be made true on both sides — including by a setter that takes a duration from the caller.

## Hint 3 — the shape of the mistake

Both flaws live on the module, not the wallet. One is a missing key in a mapping; the other is an arithmetic bound. Neither needs a private key, and both are reachable in a single transaction.

## What none of these hints tell you

The vulnerable function, the wrong variable, and the class name. If you find yourself guessing between "a missing check" and "an ordering problem", that is the intended difficulty: the fork is the oracle. Try the two candidate hypotheses as tests and let the state decide.
