# Hints — Exercise 13

Escalating. Each one narrows the search space without naming the mechanism, the function, or the bug class. Stop as soon as you have a testable hypothesis — a solver who uses hint 1 only is a Level 2 result.

## Hint 1 — where the value lives

Print the number `quote()` returns for your trade and compare it with the token's decimals. Then compare it with the raw integer the token actually moves.

## Hint 2 — what to compare

Look for a place where the code assumes a particular token has a particular number of decimals. The tokens in this protocol do not all share it.

## Hint 3 — the shape of the mistake

The victim here is the wrapper's own inventory, not another pool. Ask what bounds the payout, and whether the only bound (`minOutAmount`) can prevent an overpay.

## What none of these hints tell you

The vulnerable function, the wrong variable, and the class name. If you find yourself guessing between "a missing check" and "an ordering problem", that is the intended difficulty: the fork is the oracle. Try the two candidate hypotheses as tests and let the state decide.
