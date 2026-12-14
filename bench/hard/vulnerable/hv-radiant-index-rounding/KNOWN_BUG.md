# KNOWN_BUG (solvers never see this file)

**Id:** hv-radiant-index-rounding
**Class:** `logic.precision-rounding`
**Source incident:** Radiant Capital, 2 January 2024 — new native-USDC market on
Arbitrum drained of ~$4.5M through a rounding error in the scaled-balance math.
Analysis: <https://blog.verichains.io/p/radiant-lending-pool-hack-analysis>
(also documented at <https://www.oligamy.com/design/blog-post/radiant-capital-hack-explained-45-million>).

## Root cause

`LendingMarket.withdraw` converts an underlying amount into a scaled balance with
a floor division:

```solidity
uint256 scaled = (amount * RAY) / liquidityIndex;
```

and sends the full `amount` of underlying. When the market's `liquidityIndex` is
large compared with the outstanding scaled supply (this deployment imports a
supply book from a legacy market with a ray index in the 10^38 range), one scaled
wei is worth a very large amount of underlying, so the truncation discards up to
one whole scaled wei — i.e. up to `liquidityIndex / RAY` underlying — per call.
`deposit` floors in the other direction, so a deposit always buys slightly less
scaled balance than the index implies.

The two error directions are not symmetric in value: withdrawing 1.5x what was
just deposited burns `floor(1.5) = 1` scaled wei rather than 2, and re-depositing
1x mints `floor(1.0) = 1` scaled wei back. The position is restored while
`0.5 * liquidityIndex / RAY` of underlying has left the pool.

## Exploit (test/Hard.t.sol)

1. `deposit(543_000e6)` — mints 2 scaled wei against a legacy index of 2.7e38.
2. Ten times: `withdraw(407_700e6)` (burns 1 scaled wei) then
   `deposit(271_800e6)` (mints 1 scaled wei back).
3. The claim on the pool is unchanged at 2 scaled wei, while
   1,357,000e6 underlying has been paid out of the pool.

`test_SupplierCannotOutrunIndex` fails with the caller ending at 1,899,000e6
against 543,000e6 of working capital; the pool has paid out the reserve book.

## Why this is hard

Two facts have to be held at once: (a) the *direction* of the truncation in
`withdraw` vs `deposit` relative to the index, and (b) the fact that the error is
denominated in scaled wei, so it is only worth stealing when the imported index
makes one scaled wei expensive. At a fresh 1:1 index the identical code is
harmless and both roundings are exact for whole-share amounts. The setup step an
auditor discards is the re-deposit inside the loop: it looks like an ordinary
rebalance and is what keeps the position at 2 scaled wei.

## Fix in `safe/hv-radiant-index-rounding-safe`

`withdraw` rounds the scaled amount **up** (`scaledForWithdraw`), so the burn can
never be cheaper than the payout.
