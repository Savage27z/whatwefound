# Hints — Exercise 01

Escalating. Each one narrows the search space without naming the mechanism, the function, or the bug class. Stop as soon as you have a testable hypothesis — a solver who uses hint 1 only is a Level 2 result.

## Hint 1 — where the value lives

Enumerate every public function on the queue and, for each, ask: after this call returns, whose token balance can have gone down, and which party chose that? Write down the answer per function — one of them has an answer nobody would consent to.

## Hint 2 — what to compare

One of the settlement entry points takes a counterparty address as a *parameter*, separate from the caller. For each of its arguments, ask whether the protocol would still be correct if the caller supplied it adversarially — then look at who pays and who is credited.

## Hint 3 — the shape of the mistake

Compare the two amounts inside the per-user loop: the amount of `offer` that leaves the user and the amount of `want` that leaves the solver. Which request are those two numbers computed from, and could the same address be both a `user` and someone else's `solver`?

## What none of these hints tell you

The vulnerable function, the wrong variable, and the class name. If you find yourself guessing between "a missing check" and "an ordering problem", that is the intended difficulty: the fork is the oracle. Try the two candidate hypotheses as tests and let the state decide.
