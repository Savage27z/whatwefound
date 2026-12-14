# Rubric — Exercise 10 (100 points)

| Criterion | Points | Observable evidence |
|---|---|---|
| **Right root cause** | 60 | The write-up names the specific check or variable that is wrong (the flash repayment check being satisfied by `bond()` inside the callback, so the same BARL both repays the loan and mints shares), matches the call order in `ANSWER.md`, and explains why the existing guard misses it. Naming the class ("it's a rounding bug") without the site scores ≤ 20. |
| **PoC moves funds on the fork** | 30 | A `forge test` against block `19106654` passes and shows the attacker's balance rising at the protocol's expense. 30 = reproduces the mechanism with own-code attack; 20 = reproduces the loss but by replaying the historical calldata; 10 = only demonstrates the missing check without value moving; 0 = test does not pass. |
| **Correct minimal fix** | 10 | A diff that closes the hole without breaking the protocol's normal flow, plus a regression test that fails before and passes after. Fixing a different function, adding `nonReentrant` everywhere, or pausing the feature scores 0–3. |

Partial credit for the 60: root cause site identified but wrong direction of the exploit → 30; right area, wrong variable → 20; right function, wrong reason it is exploitable → 35.

## Common wrong answers that score zero (and why)

- A generic 'add nonReentrant' answer with no accounting change (Guards alone do not stop a legitimate `bond` call in the callback unless the flash loan is tracked internally; half marks at best.)
- "Attacker bonded and debonded repeatedly" (Bond/debond round trips at a correct price are value-neutral; without the flash step there is no profit.)

## Grading checklist

- [ ] Test passes on the pinned block.
- [ ] Attacker profit is measured, not asserted from memory.
- [ ] Root cause names the exact check/variable.
- [ ] Invariant written as a predicate on protocol state.
- [ ] Fix is smaller than the bug: no rewrites, no emergency pause.
