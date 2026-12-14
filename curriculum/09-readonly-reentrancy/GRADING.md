# Grading — Exercise 09

Triage order: does the fork reproduce (30 pts), does the mechanism match (60 pts), is the fix right (10 pts). A test that passes for the wrong reason scores 0 on mechanism even if funds move — see `rubric.md`.

## Pass condition

The solver's test must, in one run against block `17460609`, satisfy all of:

1. **It passes.** `forge test` exits 0 with the solver's assertions (not with `assertTrue(true)`).
2. **Value moves.** An account that started with no claim on the protocol (the attacker EOA or its contract) ends up holding assets it did not deposit, at the protocol's or a user's expense. Minimum threshold: ≥ 50 WETH of value recovered beyond the borrowed amount.
3. **The invariant breaks.** The test states, in a comment or assert message, the invariant of `ANSWER.md` and shows it violated.
4. **No fabricated state.** No `vm.store`/`vm.etch`/`vm.mockCall` against protocol contracts, no `deal()` into the protocol's own balance.

## Observable evidence a grader looks for

- `log_named_decimal_uint` (or asserts) of attacker balance before and after, in the asset it stole.
- The protocol-side counter that moved: the oracle's reported price of the LP collateral inside the callback versus outside it, plus your collateral withdrawals and the debt you repaid
- The single call, or short call list, that did it, at `-vvvv` trace level.

## Expected accounting delta (reference run)

| Account | Asset | Before | After | Delta |
|---|---|---|---|---|
| Attacker | WETH | 0 (flash) | ≈200 net after repaying Aave | +≈200 |
| Sturdy pool | collateral/debt | healthy | bad debt created at liquidation | −≈200 WETH |
| Oracle price of cB-stETH-STABLE | in callback | ~3× the fair value | normal after the transaction | transient ×3 |

Reference numbers come from the answer-key PoC executed on this machine (see `ANSWER.md` → *Verified run*). A correct solver reproduces the direction and magnitude; exact wei-level equality is not required unless the delta table says so.

**Status of the reference run:** PASS

## What counts as zero

- A passing test that only calls the vulnerable function but never shows the protocol's loss.
- An "exploit" that requires a privileged role, an admin key, or state the fork does not already have.
- Asserting a hard-coded profit number copied from a write-up without the state change behind it.
