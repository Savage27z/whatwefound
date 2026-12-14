# Hints — Exercise 20

Escalating. Each one narrows the search space without naming the mechanism, the function, or the bug class. Stop as soon as you have a testable hypothesis — a solver who uses hint 1 only is a Level 2 result.

## Hint 1 — where the value lives

The router is a generic executor of a byte-encoded plan. For each field of that plan, ask whether the router verifies it against something it knows — and which fields it will happily call or debit.

## Hint 2 — what to compare

Two of the router's own functions are callable by anyone and take attacker-chosen arguments. List them and find which one takes a `payer`.

## Hint 3 — the shape of the mistake

Approvals are standing permissions. Find every address with a large allowance to the router at your fork block — the exploit does not need the router to hold anything.

## What none of these hints tell you

The vulnerable function, the wrong variable, and the class name. If you find yourself guessing between "a missing check" and "an ordering problem", that is the intended difficulty: the fork is the oracle. Try the two candidate hypotheses as tests and let the state decide.
