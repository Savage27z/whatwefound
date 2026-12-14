# Hints — Exercise 17

Escalating. Each one narrows the search space without naming the mechanism, the function, or the bug class. Stop as soon as you have a testable hypothesis — a solver who uses hint 1 only is a Level 2 result.

## Hint 1 — where the value lives

Model the facility as states: funded, drawn, scheduled, repaid. For each transition, identify the *event* that should cause it — then check whether the code triggers on that event or on something weaker, like time.

## Hint 2 — what to compare

Between the two identical draw transactions, nothing happens on-chain except the passage of a day. Find what the pool does at that boundary, and what it assumes.

## Hint 3 — the shape of the mistake

The check that lets you draw is `funded − outstanding`. Ask what else, besides a repayment, can lower `outstanding` — and whether the pool can tell the difference.

## What none of these hints tell you

The vulnerable function, the wrong variable, and the class name. If you find yourself guessing between "a missing check" and "an ordering problem", that is the intended difficulty: the fork is the oracle. Try the two candidate hypotheses as tests and let the state decide.
