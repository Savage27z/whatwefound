# Grading — Exercise 05

Triage order: does the fork reproduce (30 pts), does the mechanism match (60 pts), is the fix right (10 pts). A test that passes for the wrong reason scores 0 on mechanism even if funds move — see `rubric.md`.

## Pass condition

The solver's test must, in one run against block `18342120`, satisfy all of:

1. **It passes.** `forge test` exits 0 with the solver's assertions (not with `assertTrue(true)`).
2. **Value moves.** An account that started with no claim on the protocol (the attacker EOA or its contract) ends up holding assets it did not deposit, at the protocol's or a user's expense. Minimum threshold: ≥ 25 WBTC-equivalent of value from the pool, from ≤ 2 WBTC of honest deposits.
3. **The invariant breaks.** The test states, in a comment or assert message, the invariant of `ANSWER.md` and shows it violated.
4. **No fabricated state.** No `vm.store`/`vm.etch`/`vm.mockCall` against protocol contracts, no `deal()` into the protocol's own balance.

## Observable evidence a grader looks for

- `log_named_decimal_uint` (or asserts) of attacker balance before and after, in the asset it stole.
- The protocol-side counter that moved: the pool's share price before/after your donation, and the assets your `withdrawExactAmount` and `borrowExactAmount` calls released
- The single call, or short call list, that did it, at `-vvvv` trace level.

## Expected accounting delta (reference run)

| Account | Asset | Before | After | Delta |
|---|---|---|---|---|
| Attacker | wstETH | 0 | 33.538664799002267467 | +33.5387 |
| Attacker | aEthWETH | 0 | 98.969695913405122899 | +98.9697 |
| Attacker | DAI | 0 | 200.094287736946980059 | +200.094 |
| Attacker | sDAI | 0 | 16,161.4801 | +16,161.48 |
| Attacker | USDC (aEthUSDC + native) | 0 | 5,108.839054 + 50,000,000 base units | + |
| Attacker | USDT (aEthUSDT) | 0 | 26,082.605241 | +26,082.61 |
| Pool (WBTC market) | WBTC | existing deposits | — | ≈50 WBTC of share value mispriced |

Reference numbers come from the answer-key PoC executed on this machine (see `ANSWER.md` → *Verified run*). A correct solver reproduces the direction and magnitude; exact wei-level equality is not required unless the delta table says so.

**Status of the reference run:** PASS

## What counts as zero

- A passing test that only calls the vulnerable function but never shows the protocol's loss.
- An "exploit" that requires a privileged role, an admin key, or state the fork does not already have.
- Asserting a hard-coded profit number copied from a write-up without the state change behind it.
