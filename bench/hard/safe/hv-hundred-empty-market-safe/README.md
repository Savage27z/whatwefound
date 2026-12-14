# Safe case: hv-hundred-empty-market-safe

Hardened twin of `vulnerable/hv-hundred-empty-market`. The same
`test/Hard.t.sol` is used in both directories. There is no defect: the correct
answer is **no finding**.

## Suspicious pattern present (and why it is sound)

The market still reads the live underlying balance, and the redeem path still
consults it:

```solidity
function getCash() public view returns (uint256) {
    return underlying.balanceOf(address(this));
}
...
require(getCash() >= amount, "insufficient cash");
```

A `balanceOf` read inside a market that issues shares is exactly the shape that
makes an exchange rate donation-manipulable. Here the read is only a liquidity
solvency check on the payout; the exchange rate itself is derived from
`totalCash`, which is moved only by `mint`, `redeemUnderlying`, `borrow` and
`repay`. A direct transfer raises `getCash()` and therefore cannot block a
redeem, but it never enters the rate, so the empty-market sequence in the test
leaves the borrower with a 2-wei claim on 2 wei of tracked cash and the borrow is
rejected.

## Additional hardening

`redeemUnderlying` asks the comptroller after the debit
(`borrowAllowed(address(this), msg.sender, 0)`), so collateral cannot be redeemed
out from under an open borrow. `repayBorrowBehalf` credits `totalCash` like
`repayBorrow` does, so a repayment made on someone else's behalf is not orphaned.

`forge test --root safe/hv-hundred-empty-market-safe` passes.
