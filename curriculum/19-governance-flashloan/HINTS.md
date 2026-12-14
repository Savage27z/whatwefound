# Hints — Exercise 19

Escalating. Each one narrows the search space without naming the mechanism, the function, or the bug class. Stop as soon as you have a testable hypothesis — a solver who uses hint 1 only is a Level 2 result.

## Hint 1 — where the value lives

Start from the most powerful role in the protocol and work backwards to who can assign it. Then work backwards again to what it costs to become that assigner.

## Hint 2 — what to compare

Read the vote-counting rules: the quorum constants, the power function, and whether the stake is snapshotted. One of these makes the cost of a deciding vote embarrassingly small.

## Hint 3 — the shape of the mistake

The privileged role does not hold assets — it chooses a dependency. Find every place the protocol asks an external contract 'where should these tokens go?', and ask what happens if governance points it at you.

## What none of these hints tell you

The vulnerable function, the wrong variable, and the class name. If you find yourself guessing between "a missing check" and "an ordering problem", that is the intended difficulty: the fork is the oracle. Try the two candidate hypotheses as tests and let the state decide.
