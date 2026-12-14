# Hints — Exercise 10

Escalating. Each one narrows the search space without naming the mechanism, the function, or the bug class. Stop as soon as you have a testable hypothesis — a solver who uses hint 1 only is a Level 2 result.

## Hint 1 — where the value lives

Follow the underlying token through one full call: it leaves the wrapper, comes back, and something else happens at the same time. Write down everything that changed, in the wrapper's own storage.

## Hint 2 — what to compare

The wrapper decides 'am I repaid?' by looking at a balance it does not exclusively control during the call. Find every function that can move that balance, and check which of them can be called from inside the callback.

## Hint 3 — the shape of the mistake

The attacker uses two functions in the same transaction, and the second one is not a mistake — it is a legitimate conversion. The bug is that the first function treats the conversion as repayment.

## What none of these hints tell you

The vulnerable function, the wrong variable, and the class name. If you find yourself guessing between "a missing check" and "an ordering problem", that is the intended difficulty: the fork is the oracle. Try the two candidate hypotheses as tests and let the state decide.
