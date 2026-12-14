# Hints — Exercise 18

Escalating. Each one narrows the search space without naming the mechanism, the function, or the bug class. Stop as soon as you have a testable hypothesis — a solver who uses hint 1 only is a Level 2 result.

## Hint 1 — where the value lives

A signed report is a statement about a moment in time. List every property of a report the consumer validates before storing it, and ask which property ties it to *now*.

## Hint 2 — what to compare

The attacker does not need to compromise anything: some historical payloads are already public. Ask what happens if you feed the contract one of those, and which comparison would have rejected it.

## Hint 3 — the shape of the mistake

The feed lives in storage with a timestamp. Compare the timestamp of the report you are submitting with the one already there — the protocol never does, and that is the whole exercise.

## What none of these hints tell you

The vulnerable function, the wrong variable, and the class name. If you find yourself guessing between "a missing check" and "an ordering problem", that is the intended difficulty: the fork is the oracle. Try the two candidate hypotheses as tests and let the state decide.
