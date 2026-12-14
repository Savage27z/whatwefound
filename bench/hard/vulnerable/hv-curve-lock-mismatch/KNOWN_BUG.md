# KNOWN_BUG (solvers never see this file)

**Id:** hv-curve-lock-mismatch
**Class:** `reentrancy.cross-function`
**Source incident:** Curve Finance, 30 July 2023 — several Vyper pools were drained
when the `@nonreentrant` guard did not cover every entry point that touched pool
balances (~$70M across pools).
Analysis: <https://www.certik.com/blog/vyper-incident-anaylsis>
(also <https://www.chainalysis.com/blog/curve-finance-liquidity-pool-hack/>).

## Root cause

`Pool` guards each entry point with a lock keyed by name:

* `removeLiquidity` → `LOCK_WITHDRAW`
* `exit` → `LOCK_EXIT`
* `exchange` → `LOCK_EXCHANGE`
* `addLiquidity` → `LOCK_ADD`

Both `removeLiquidity` and `exit` reach the same private `_remove`, so two
different keys guard the same state transition. Because `_remove` pays the ETH leg
with a low-level call *before* it debits the caller's LP balance, a contract whose
`receive()` calls `exit()` re-enters `_remove` while the caller still holds the LP
it is in the middle of redeeming. The secondary call burns the balance and pays
out in full; the outer frame then finds a zero balance, clamps the burn to zero
and simply returns.

## Exploit (test/Hard.t.sol)

1. `pool.addLiquidity{value: 200e18}(200e18)` — 200e18 LP.
2. `pool.removeLiquidity(200e18)` — the ETH leg calls back into the test contract.
3. From `receive()`, `pool.exit()` — allowed because the lock key differs; pays out
   the same 200e18 LP a second time and burns it.
4. The outer frame resumes with a zero balance and completes.

`test_UnwindPaysExactlyOnce` fails with 400e18 ETH and 400e18 token returned for a
200/200 position, draining the provider's side of the pool.

## Why this is hard

The guard is present on every external function, so a reviewer who greps for
`nonReentrant` sees full coverage; the defect is that the *keys partition the
entry points* rather than protecting the shared state transition. The second fact
is the ordering inside `_remove`: the payout precedes the LP debit, which is what
makes the re-entry pay twice instead of reverting. Either fact alone is
invisible — with CEI-correct ordering the split keys are harmless, and with a
single key the ordering is unreachable. The step an auditor discards is the plain
`receive()` on the caller, which looks like ordinary ETH handling.

## Fix in `safe/hv-curve-lock-mismatch-safe`

`_remove` debits the LP balance and the supply before the ETH call, so a
re-entrant `exit()` redeems a zero position even though the keys still differ.
