# Hints — Exercise 02

Escalating. Each one narrows the search space without naming the mechanism, the function, or the bug class. Stop as soon as you have a testable hypothesis — a solver who uses hint 1 only is a Level 2 result.

## Hint 1 — where the value lives

Take the account lifecycle as a state machine: predictor address → funded → deployed → initialized → used. For each transition, find the code that is supposed to make it happen exactly once, and check what type of storage records it.

## Hint 2 — what to compare

The proxy's constructor does two things in sequence. Ask what state each of those two things leaves behind, and how long that state lives — one constructor-scoped guarantee may be weaker than it looks.

## Hint 3 — the shape of the mistake

You do not need a signature, a role, or a vulnerability in the validator. The account will happily run arbitrary code in its own context if you can make its initializer accept your payload a second time within one transaction.

## What none of these hints tell you

The vulnerable function, the wrong variable, and the class name. If you find yourself guessing between "a missing check" and "an ordering problem", that is the intended difficulty: the fork is the oracle. Try the two candidate hypotheses as tests and let the state decide.
