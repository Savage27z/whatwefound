# Hints — Exercise 11

Escalating. Each one narrows the search space without naming the mechanism, the function, or the bug class. Stop as soon as you have a testable hypothesis — a solver who uses hint 1 only is a Level 2 result.

## Hint 1 — where the value lives

Two roles close a liquidation: the party that owes and the party that pays. Ask what the protocol would look like if the same address could hold both — then check whether it does anything to prevent that.

## Hint 2 — what to compare

Follow the collateral after the auction 'settles'. It leaves the pool through a different entry point than the one that settled the debt; check what that entry point requires before it will move collateral.

## Hint 3 — the shape of the mistake

The settlement price in this protocol is computed, not fetched. Compute it yourself at the moment of your call and compare it with the collateral's value — the gap is your profit, and it exists because you supply both inputs.

## What none of these hints tell you

The vulnerable function, the wrong variable, and the class name. If you find yourself guessing between "a missing check" and "an ordering problem", that is the intended difficulty: the fork is the oracle. Try the two candidate hypotheses as tests and let the state decide.
