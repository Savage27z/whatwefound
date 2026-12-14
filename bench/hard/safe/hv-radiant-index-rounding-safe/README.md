# Safe case: hv-radiant-index-rounding-safe

Hardened twin of `vulnerable/hv-radiant-index-rounding`. The same
`test/Hard.t.sol` is used in both directories, so the only variable is the
contract. There is no defect: the correct answer is **no finding**.

## Suspicious pattern present (and why it is sound)

`scaledForWithdraw` performs the ceiling division inside an `unchecked` block:

```solidity
function scaledForWithdraw(uint256 amount) public view returns (uint256) {
    unchecked {
        uint256 n = amount * RAY;
        return (n + liquidityIndex - 1) / liquidityIndex;
    }
}
```

Unchecked arithmetic in a conversion that also has an addition is the shape that
usually hides a wrap. It is sound here because `amount * RAY` is bounded by
`type(uint256).max / RAY` on any amount that could ever be supplied against the
market's cash, and `n + liquidityIndex - 1` cannot carry for the same reason.
The check that matters is the direction: rounding the burn up makes the payout
and the debit move together, so the deposit/withdraw loop in the test nets a loss
of one scaled wei per pass instead of a gain.

## Additional hardening

Both conversions are now ceilings. `scaledForBorrow` books the debt a borrow
creates, on the same round-up as `scaledForWithdraw`: a floor there would let
`amount * RAY / liquidityIndex` round a whole borrow to zero scaled wei at a
coarse index, so the debt would never be recorded and the capacity check would
never shrink. `repay` is booked in the matching unit — a full repayment clears
the whole scaled debt, a partial one clears only the scaled wei it pays for — so
the aggregate never runs ahead of what has been repaid.

`forge test --root safe/hv-radiant-index-rounding-safe` passes.
