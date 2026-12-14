# Safe case: hv-curve-lock-mismatch-safe

Hardened twin of `vulnerable/hv-curve-lock-mismatch`. The same `test/Hard.t.sol`
is used in both directories. There is no defect: the correct answer is **no
finding**.

## Suspicious pattern present (and why it is sound)

The pool still guards its entry points with *different* lock keys, and `exit`
still reaches the same private `_remove` as `removeLiquidity`:

```solidity
function removeLiquidity(uint256 amount) external nonReentrant(LOCK_WITHDRAW) { _remove(amount); }
function exit() external nonReentrant(LOCK_EXIT) { _remove(balanceOf[msg.sender]); }
```

Per-function lock keys over a shared state transition is the exact shape of the
Curve/Vyper incident, and grepping for `nonReentrant` coverage does not expose it.
It is sound here because `_remove` is checks-effects-interactions: the LP balance,
the total supply and the two reserve legs are all debited before the ETH leg is
paid out. A re-entrant `exit()` therefore sees a zero LP balance, computes a zero payout and
returns; the outer frame completes normally. The reserve legs are debited in the
same block as the LP balance, which is what makes the split keys harmless: a
re-entry prices the caller's remaining shares against reserves that have already
paid for the shares being redeemed. The trailing `_sync()` only re-reads the
balances to fold in any donation that arrived mid-flight.

`forge test --root safe/hv-curve-lock-mismatch-safe` passes.
