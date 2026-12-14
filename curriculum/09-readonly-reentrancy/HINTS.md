# Hints — Exercise 09

Escalating. Each one narrows the search space without naming the mechanism, the function, or the bug class. Stop as soon as you have a testable hypothesis — a solver who uses hint 1 only is a Level 2 result.

## Hint 1 — where the value lives

Print the price of the collateral token at several points inside a single transaction in which you interact with a third-party pool. If it differs between points, ask which of those points the protocol is willing to consult.

## Hint 2 — what to compare

The protocol lets a user change which of their assets count as collateral. Ask at what moments that is allowed, and what the user could gain by doing it while another call of theirs is half-finished.

## Hint 3 — the shape of the mistake

One of the two collaterals is being *removed* from the pool during the manipulation. The attacker keeps the other one. Look at the order of the transfers in a pool exit, and who is called in between.

## What none of these hints tell you

The vulnerable function, the wrong variable, and the class name. If you find yourself guessing between "a missing check" and "an ordering problem", that is the intended difficulty: the fork is the oracle. Try the two candidate hypotheses as tests and let the state decide.
