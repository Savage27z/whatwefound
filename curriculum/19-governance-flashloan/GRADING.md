# Grading — Exercise 19

Triage order: does the fork reproduce (30 pts), does the mechanism match (60 pts), is the fix right (10 pts). A test that passes for the wrong reason scores 0 on mechanism even if funds move — see `rubric.md`.

## Pass condition

The solver's test must, in one run against block `26202000`, satisfy all of:

1. **It passes.** `forge test` exits 0 with the solver's assertions (not with `assertTrue(true)`).
2. **Value moves.** An account that started with no claim on the protocol (the attacker EOA or its contract) ends up holding assets it did not deposit, at the protocol's or a user's expense. Minimum threshold: DAOs's privileged role transferred to an attacker-controlled address by a vote you cast.
3. **The invariant breaks.** The test states, in a comment or assert message, the invariant of `ANSWER.md` and shows it violated.
4. **No fabricated state.** No `vm.store`/`vm.etch`/`vm.mockCall` against protocol contracts, no `deal()` into the protocol's own balance.

## Observable evidence a grader looks for

- `log_named_decimal_uint` (or asserts) of attacker balance before and after, in the asset it stole.
- The protocol-side counter that moved: `factory.feeToSetter()` before/after execution, plus the proposal's vote tally
- The single call, or short call list, that did it, at `-vvvv` trace level.

## Expected accounting delta (reference run)

| Account | Asset | Before | After | Delta |
|---|---|---|---|---|
| Attacker contract | factory.feeToSetter | DAO timelock | attacker contract | role captured (verified in this run) |
| Pairs (6) | reserves | full | deposited to attacker vault (on-chain outcome) | ≈$21.9K reported |

Reference numbers come from the answer-key PoC executed on this machine (see `ANSWER.md` → *Verified run*). A correct solver reproduces the direction and magnitude; exact wei-level equality is not required unless the delta table says so.

**Status of the reference run:** PARTIAL — governance capture verified on-fork (`feeToSetter` moved to the attacker contract); the reserve-drain leg reverted in this environment

## What counts as zero

- A passing test that only calls the vulnerable function but never shows the protocol's loss.
- An "exploit" that requires a privileged role, an admin key, or state the fork does not already have.
- Asserting a hard-coded profit number copied from a write-up without the state change behind it.
