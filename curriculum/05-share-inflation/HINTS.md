# Hints — Exercise 05

Escalating. Each one narrows the search space without naming the mechanism, the function, or the bug class. Stop as soon as you have a testable hypothesis — a solver who uses hint 1 only is a Level 2 result.

## Hint 1 — where the value lives

Track the two components of the pool's share price across a sequence of *legitimate* calls. Identify a call that changes one of them without changing the other, and ask who benefits from that divergence.

## Hint 2 — what to compare

The vulnerable market is fresh, with a two-share supply. Ask what a single transfer of the underlying, made by anyone, does to the value of those two shares.

## Hint 3 — the shape of the mistake

The withdraw function converts an amount of underlying into an amount of shares. With a share supply of 2 and a pool of 52, what integer does that conversion produce, and does the function refuse it?

## What none of these hints tell you

The vulnerable function, the wrong variable, and the class name. If you find yourself guessing between "a missing check" and "an ordering problem", that is the intended difficulty: the fork is the oracle. Try the two candidate hypotheses as tests and let the state decide.
