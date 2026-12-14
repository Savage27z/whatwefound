# Hints — Exercise 08

Escalating. Each one narrows the search space without naming the mechanism, the function, or the bug class. Stop as soon as you have a testable hypothesis — a solver who uses hint 1 only is a Level 2 result.

## Hint 1 — where the value lives

A reward index is a (index, balance) pair per holder. Find every path that changes a holder's balance, and check whether each path also updates that holder's index.

## Hint 2 — what to compare

Two holders with identical balances and identical entry times can be treated differently depending on *how* they got their shares. Identify the acquisition methods the contract knows about, and the one it ignores.

## Hint 3 — the shape of the mistake

The vulnerable settlement function pays `(index_now − index_at_entry) × balance`. What does the contract use as `index_at_entry` for an address that never bought anything, and what does it use for the unit of `balance` when the address has never restaked?

## What none of these hints tell you

The vulnerable function, the wrong variable, and the class name. If you find yourself guessing between "a missing check" and "an ordering problem", that is the intended difficulty: the fork is the oracle. Try the two candidate hypotheses as tests and let the state decide.
