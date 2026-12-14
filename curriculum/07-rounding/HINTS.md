# Hints — Exercise 07

Escalating. Each one narrows the search space without naming the mechanism, the function, or the bug class. Stop as soon as you have a testable hypothesis — a solver who uses hint 1 only is a Level 2 result.

## Hint 1 — where the value lives

Write down the price the protocol quotes for redeeming 1 unit, then for 100 units, then for two redeems of 50 units. If the third number differs from the second, you have found the class of bug without yet knowing the code.

## Hint 2 — what to compare

The payout uses a quantity computed *inside* the redemption (an estimate about the future state) rather than a quantity of the starting state. Which of the two should not exist in a price?

## Hint 3 — the shape of the mistake

Something also changes between calls besides the pool balance: a factor that is supposed to smooth large redemptions. Check whether it is applied once per operation or once per amount.

## What none of these hints tell you

The vulnerable function, the wrong variable, and the class name. If you find yourself guessing between "a missing check" and "an ordering problem", that is the intended difficulty: the fork is the oracle. Try the two candidate hypotheses as tests and let the state decide.
