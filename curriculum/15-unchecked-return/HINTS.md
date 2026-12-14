# Hints — Exercise 15

Escalating. Each one narrows the search space without naming the mechanism, the function, or the bug class. Stop as soon as you have a testable hypothesis — a solver who uses hint 1 only is a Level 2 result.

## Hint 1 — where the value lives

Find the one function any address can call, and look at every number it *receives* rather than computes. For each, ask: could this number be produced without the corresponding assets moving?

## Hint 2 — what to compare

The module's own balance is the ground truth it never consults. Compare the balance before and after the external call it makes, and compare that delta with the value it credits.

## Hint 3 — the shape of the mistake

The attacker's contract is indistinguishable from a legitimate source from the module's point of view, because nothing defines what a legitimate source is. That is two bugs in one line: who may answer, and whether the answer is checked.

## What none of these hints tell you

The vulnerable function, the wrong variable, and the class name. If you find yourself guessing between "a missing check" and "an ordering problem", that is the intended difficulty: the fork is the oracle. Try the two candidate hypotheses as tests and let the state decide.
