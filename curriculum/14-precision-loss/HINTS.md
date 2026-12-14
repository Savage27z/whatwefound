# Hints — Exercise 14

Escalating. Each one narrows the search space without naming the mechanism, the function, or the bug class. Stop as soon as you have a testable hypothesis — a solver who uses hint 1 only is a Level 2 result.

## Hint 1 — where the value lives

The pool's redemption math converts an LP amount into a per-asset amount through a fraction with a small denominator. Compute that fraction for LP amounts of 50%, 90%, 15/16 and 99% of supply and see whether it remains faithful.

## Hint 2 — what to compare

A pool that holds 16 assets and assumes each reserve is positive. What happens to its pricing when one reserve becomes exactly zero, and can you reach that state yourself?

## Hint 3 — the shape of the mistake

You do not need to steal more than the pool can give in one call. You need one asset's reserve to hit zero, after which the rest follows through ordinary swaps of one unit.

## What none of these hints tell you

The vulnerable function, the wrong variable, and the class name. If you find yourself guessing between "a missing check" and "an ordering problem", that is the intended difficulty: the fork is the oracle. Try the two candidate hypotheses as tests and let the state decide.
