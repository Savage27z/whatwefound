# KNOWN_BUG (solvers never see this file)

**Id:** hv-euler-donate-self
**Class:** `logic.self-reference`
**Source incident:** Euler Finance, 13 March 2023 — `donateToReserves` omitted the
liquidity check, letting a leveraged position be pushed into the maximum-discount
liquidation band and then purchased by the attacker's own second account (~$197M).
Analysis: <https://www.coinbase.com/blog/euler-compromise-investigation-part-1-the-exploit>
(also <https://www.certik.com/blog/euler-finance-incident-analysis>).

## Root cause

`Market.donateToReserves(account, amount)` moves collateral into the protocol
reserve. The health check is applied only when a keeper donates on someone else's
behalf:

```solidity
if (msg.sender != account) {
    require(risk.health(account, ...) >= RATE, "health");
}
```

An account that donates its own collateral therefore skips the check entirely.
`RiskEngine.liquidationBonus` widens the discount as health falls and saturates at
20%, and `liquidate` pays the liquidator `repayAmount * (1 + bonus)` of collateral.
A borrower who deliberately donates a slice of their own collateral can therefore
force its position into the 20% band and have a second account — the same
operator — buy the collateral back at a 20% discount, defaulting on the remainder
of the debt.

## Exploit (test/Hard.t.sol)

1. `market.post(1_000_000e18)` — collateral at the 0.9 loan-to-value limit.
2. `market.borrow(900_000e18)` — health exactly 1.0.
3. `market.donateToReserves(self, 45_000e18)` — health drops to 0.955, which
   saturates the discount at 20%; the check is skipped because `msg.sender` is the
   account.
4. `helper.run(self, funding, maxRepay)` — the operator's second address calls
   `market.liquidate(self, 900_000e18)`, which caps the seizure at the remaining
   955,000e18 and charges 955,000 / 1.2 = 795,833e18 for it.

`test_LiquidationDiscountNotSelfServable` fails with a profit of ~59,167e18 and
104,167e18 of debt left in the pool with no collateral behind it.

## Why this is hard

The discount curve and the health check have to be read together: the donation is
harmless on its own (it only moves value between the position and the reserve) and
becomes profitable only because `liquidationBonus` is a function of the health the
donation destroys. The step an auditor discards is the donation itself — 45k
against a 1M position, classified as routine housekeeping.

## Fix in `safe/hv-euler-donate-self-safe`

The health check runs for every donation, so a position cannot be pushed into the
discount band by its own owner.
