# Rubric — Exercise 20 (100 points)

| Criterion | Points | Observable evidence |
|---|---|---|
| **Right root cause** | 60 | The write-up names the specific check or variable that is wrong (the unvalidated `pool` target in the route plus the caller-supplied `payer` in `uniswapV3SwapCallback`), matches the call order in `ANSWER.md`, and explains why the existing guard misses it. Naming the class ("it's a rounding bug") without the site scores ≤ 20. |
| **PoC moves funds on the fork** | 30 | A `forge test` against block `17007841` passes and shows the attacker's balance rising at the protocol's expense. 30 = reproduces the mechanism with own-code attack; 20 = reproduces the loss but by replaying the historical calldata; 10 = only demonstrates the missing check without value moving; 0 = test does not pass. |
| **Correct minimal fix** | 10 | A diff that closes the hole without breaking the protocol's normal flow, plus a regression test that fails before and passes after. Fixing a different function, adding `nonReentrant` everywhere, or pausing the feature scores 0–3. |

Partial credit for the 60: root cause site identified but wrong direction of the exploit → 30; right area, wrong variable → 20; right function, wrong reason it is exploitable → 35.

## Common wrong answers that score zero (and why)

- "Attacker got a user approval by phishing" (No phishing: the victim approved the genuine router at an earlier time, and that approval is what is drained.)
- "SushiSwap's pools were drained" (No pool loses funds; only users with outstanding router approvals do.)

## Grading checklist

- [ ] Test passes on the pinned block.
- [ ] Attacker profit is measured, not asserted from memory.
- [ ] Root cause names the exact check/variable.
- [ ] Invariant written as a predicate on protocol state.
- [ ] Fix is smaller than the bug: no rewrites, no emergency pause.
