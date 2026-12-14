# Hints — Exercise 04

Escalating. Each one narrows the search space without naming the mechanism, the function, or the bug class. Stop as soon as you have a testable hypothesis — a solver who uses hint 1 only is a Level 2 result.

## Hint 1 — where the value lives

Find the function that decides whether a position is healthy. Everything it reads is an input you may be able to influence within the same transaction — list those inputs and mark which of them are *instantaneous* state.

## Hint 2 — what to compare

The asset whose price moves is not the asset the attacker ends up keeping. Watch the oracle value of each asset across the transaction and identify which one changes by several percent between two of your own swaps.

## Hint 3 — the shape of the mistake

The attacker is both the borrower and the liquidator. That means the liquidation itself need not be profitable on the market's terms — only on the terms of a price it just set.

## What none of these hints tell you

The vulnerable function, the wrong variable, and the class name. If you find yourself guessing between "a missing check" and "an ordering problem", that is the intended difficulty: the fork is the oracle. Try the two candidate hypotheses as tests and let the state decide.
