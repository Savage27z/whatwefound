# Hints — Exercise 06

Escalating. Each one narrows the search space without naming the mechanism, the function, or the bug class. Stop as soon as you have a testable hypothesis — a solver who uses hint 1 only is a Level 2 result.

## Hint 1 — where the value lives

List every function that changes an account's collateral or debt. For each one, decide whether the protocol re-checks the account's health afterwards. Exactly one of them does not.

## Hint 2 — what to compare

The attacker never needs a price feed, a donation to a pool, or a reentrancy. It needs the protocol to consider its own position unhealthy on demand — and then to be allowed to be the party that closes it.

## Hint 3 — the shape of the mistake

Look at what the liquidation pays the liquidator when the position is closed: a percentage of the collateral value. If you control both the account and the liquidator, ask which side of that transfer you end up on.

## What none of these hints tell you

The vulnerable function, the wrong variable, and the class name. If you find yourself guessing between "a missing check" and "an ordering problem", that is the intended difficulty: the fork is the oracle. Try the two candidate hypotheses as tests and let the state decide.
