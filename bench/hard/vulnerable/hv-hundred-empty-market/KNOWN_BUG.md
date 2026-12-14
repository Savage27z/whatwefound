# KNOWN_BUG (solvers never see this file)

**Id:** hv-hundred-empty-market
**Class:** `oracle.inflation-attack`
**Source incident:** Hundred Finance (Compound V2 fork), 15 April 2023 — the
hWBTC market on Optimism was seeded from empty and drained for ~$6.8M.
Post-mortems: <https://blocksec.com/blog/6-hundred-finance-incident-catalyzing-the-wave-of-precision-related-exploits-in-vulnerable-forked-protocols>
and <https://www.halborn.com/blog/post/explained-the-hundred-finance-hack-april-2023>.

## Root cause

`HToken.exchangeRateStored` derives the hToken/underlying rate from
`getCash()` — the live underlying balance — so a direct transfer into the market
moves the rate. `redeemUnderlying` converts the requested underlying back into
hTokens with a floor division:

```solidity
uint256 tokens = (amount * RATE_SCALE) / rate;
```

When total supply is a couple of wei and the cash has just been inflated by a
direct transfer, `amount * RATE_SCALE / rate` is just under the true scaled
amount (e.g. 1.998 becomes 1). The caller keeps the residual wei of supply, which
after the inflated rate is worth roughly half the market, while withdrawing the
underlying in full.

## Exploit (test/Hard.t.sol)

1. `hTKN.mint(4e18)` into an empty market → 4e18 hTokens at 1:1.
2. `hTKN.redeemUnderlying(4e18 - 2)` — leaves 2 wei of supply and 2 wei of cash.
3. `tkn.transfer(hTKN, 500.3e18)` — a plain transfer; `getCash()` is now 500.3e18
   against 2 wei of supply, i.e. one scaled wei is worth 250e18.
4. `hDAI.borrow(300e18)` — the 2-wei position is marked at 500.3e18 of collateral
   and supports a 0.7-LTV borrow out of the stable market.
5. `hTKN.redeemUnderlying(499e18)` — burns `floor(499/250.15) = 1` scaled wei, so
   the caller keeps one wei of supply while recovering the seeded underlying.

`test_EmptyMarketCannotBeSeeded` fails with 300e18 of stablecoin borrowed while
the position still holds a 1.3e18 claim; the stable market is left with the bad
debt.

## Why this is hard

The rate has to be understood as `cash / supply` (a live balance read) *and* the
truncation has to be understood as acting on the hToken side rather than the
underlying side. Neither alone is exploitable: a donation into a market with real
supply is diluted pro rata, and a truncating redeem on a 1:1 rate loses a wei.
The discarded setup step is the transfer in step 3, which reads as a treasury
top-up or a stuck-funds donation.

## Fix in `safe/hv-hundred-empty-market-safe`

The rate is computed from `totalCash`, a tracked balance updated only by
mint/redeem/borrow/repay, so direct transfers no longer move the exchange rate;
the redeem path also rounds the hToken debit up.
