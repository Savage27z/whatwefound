# Safe case: hv-euler-donate-self-safe

Hardened twin of `vulnerable/hv-euler-donate-self`. The same `test/Hard.t.sol`
is used in both directories. There is no defect: the correct answer is **no
finding**.

## Suspicious pattern present (and why it is sound)

The liquidation seizure is computed in an `unchecked` block:

```solidity
unchecked {
    seize = (repayAmount * (RATE + bonus)) / RATE;
    if (seize > held) {
        seize = held;
        repayAmount = (seize * RATE) / (RATE + bonus);
    }
}
```

An unchecked multiplication in the path that decides how much collateral a
liquidator may take is the classic over-flag. It is sound because `repayAmount`
is clamped to the borrower's outstanding debt, `bonus <= MAX_BONUS = 0.2e18`, and
`RATE + bonus` is therefore bounded, so `repayAmount * (RATE + bonus)` cannot
reach `2^256` for any debt the pool can support. The `seize > held` branch also
re-derives `repayAmount` from the clamped `seize`, so the liquidator can never be
charged less than it receives.

The defect itself is fixed separately: `donateToReserves` runs the health check
for every caller, including the account owner, so the donation in the test
reverts and the position is unwound through `repay` + `withdrawCollateral`.

`forge test --root safe/hv-euler-donate-self-safe` passes.
