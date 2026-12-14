# Hints — Exercise 16

Escalating. Each one narrows the search space without naming the mechanism, the function, or the bug class. Stop as soon as you have a testable hypothesis — a solver who uses hint 1 only is a Level 2 result.

## Hint 1 — where the value lives

Compare a pair's `getReserves()` with `balanceOf(pair)` after moving the token in. If the two numbers can differ, ask which of the pair's public functions lets the difference change the curve.

## Hint 2 — what to compare

One of the two tokens has a fee on transfer. Enumerate exactly which of the pair's functions would then be unsafe, and what an attacker could do with each of them.

## Hint 3 — the shape of the mistake

The attacker removes value from the AMM's *denominator* instead of adding to its numerator. Nothing is stolen from the pool directly — the price is simply made wrong enough that one final swap is worth the whole AIC side.

## What none of these hints tell you

The vulnerable function, the wrong variable, and the class name. If you find yourself guessing between "a missing check" and "an ordering problem", that is the intended difficulty: the fork is the oracle. Try the two candidate hypotheses as tests and let the state decide.
