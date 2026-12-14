# logic.liquidation-logic

**When to look for this:** `liquidate`/`seize`/`absorb` exists and you ask three questions — is the position *actually* underwater, is the seizure amount computed in the right units, and can the borrower be the liquidator?

## Shape of the bug

The liquidation path is the protocol's most arithmetic-dense function and it is usually tested only for the happy path. Five recurring defects: (a) the health check uses the *pre-repayment* state or a different price snapshot than the seizure math, so a healthy position is liquidatable for one block; (b) the collateral seized is computed with the two assets' decimals swapped or inverted (`debt * priceDebt / priceCollateral` instead of `debt * priceCollateral / priceDebt`), giving the liquidator 1e12 too much; (c) self-liquidation is permitted, so a borrower liquidates their own underwater position and takes the bonus out of the pool (the protocol pays the liquidator bonus to itself); (d) the bonus is applied twice (once in the seizure formula, once in the `repay` credit), or the close factor is bypassed so a 1-wei repayment seizes 100% of collateral; (e) no `require(bonus <= maxBonus)`, so a governance/storage write to the bonus can drain the market.

## Where it lives

- Lending markets (`liquidationCall`, `liquidateBorrow`, `liquidate`, `absorb`), including forks of Aave/Compound/Euler/Compound-III
- Perp engines (`liquidatePosition`, `liquidateAccount`, `_liquidate`)
- CDP/stablecoin systems (`liquidateVault`, `auction`)
- Isolated-pool forks where `closeFactor` / `liquidationThreshold` are per-market
- Cross-margin accounts where several assets are seized at once

## Smell list

1. `liquidate` does not re-check `isLiquidatable(borrower)` *after* computing the repay amount, or checks with a price fetched before the repayment.
2. `seizeAmount = repayAmount * collateralPrice / debtPrice` with the two prices in the wrong numerator, or `collateralDecimals`/`debtDecimals` not normalised.
3. `require(msg.sender != borrower)` missing — self-liquidation pays the bonus to the debtor.
4. The liquidation bonus is applied in both the seize computation and the debt reduction (`seize = repay * (1 + bonus)` and `debt -= repay * (1 + bonus)`).
5. `closeFactor` used as `repay = debt * closeFactor` without a cap when `debt * closeFactor` exceeds the position's collateral (partial seizure not enforced).
6. No minimum-size check: a 1-wei repayment costs more gas than it returns but still flips accounting state (griefing/event poisoning).
7. Auction/kick-style liquidation with no `startingPrice` floor or an unbounded `maxDiscount`.
8. Collateral price and debt price fetched from different oracles with different staleness windows (liquidation at a hybrid price).
9. Liquidation of positions whose collateral is the protocol's own token (self-referential, see `logic.self-reference`).

## Grep / search strings

```bash
rg -n --glob '*.sol' 'function (liquidate\w*|seize|absorb|auction|kick|liquidationCall)\('
rg -n --glob '*.sol' 'closeFactor|liquidationThreshold|liquidationBonus|maxLiquidation'
rg -n --glob '*.sol' 'seizeAmount|seized|collateralToSeize|repayAmount'
rg -n --glob '*.sol' 'healthFactor|isLiquidatable|isSolvent|_isHealthy'
rg -n --glob '*.sol' 'decimals\(\)' | rg -i 'collat|debt|seiz'
rg -n --glob '*.sol' 'msg\.sender\s*!=\s*\w*borrower|selfLiquidat'
```

## Invariants to break

1. `assert(healthFactor(borrower) < 1e18)` immediately before any seizure; `assert(healthFactor(borrower) >= 1e18)` immediately after a *successful* liquidation (liquidation must restore, not worsen, solvency).
2. `assert(sum(collateralSeized * price) <= sum(debtRepaid * price) * (1 + maxBonus))` — the liquidator never extracts more than debt + the bounded bonus.
3. `assert(totalCollateral + totalDebt` is preserved within `bonus` tolerance after every liquidation`)` — no value created by the seizure arithmetic.
4. `assert(liquidate(borrower, msg.sender == borrower) reverts)` — self-liquidation is rejected.
5. `assert(decimalsNormalised)` — a 1e6-decimals debt against a 1e18-decimals collateral repays exactly `debtAmount` of value.

## Attack recipe

1. Map the health check and the seizure formula. Confirm they use the same price call and that `msg.sender != borrower` is not enforced.
2. Find the cheapest way to make a position marginally unhealthy (self-owned position + a small price push, or a 1-wei borrow against a 1-wei collateral) — you want the *seizure* to be large relative to the repayment.
3. Repay the minimum that makes the position liquidatable (or use a flash loan to fund the repay), then liquidate your own or a victim's position and take the bonus in collateral.
4. If the units are wrong (inverted prices/decimals), the seizure per unit of debt is 1e12 larger — liquidate one position for the whole market's collateral.
5. Unwind: sell the seized collateral, repay the flash loan, keep the bonus. If the pool is left insolvent, that loss is socialised to depositors.

## False positives

- `require(health < 1)` is enforced inside `_liquidate` after the amount is clamped with `min(debt, maxRepay)`.
- Prices come from one oracle snapshot taken at the start of the transaction and the code re-derives health from it consistently.
- Self-liquidation is intentionally allowed but with the bonus redirected to the reserves (no value escape).
- The close factor and bonus are `immutable`/`constant` with sane values, and decimals are normalised through a shared helper.
- A "liquidation" is really a Dutch auction with a bounded discount and a floor price from the oracle.

## Confirmed examples

1. **Euler Finance, 2023-03-13** (Ethereum, $197M). The attacker created a leveraged position, then used `donateToReserves` and a self-liquidation path (`liquidate`) where the health computation did not account for the donated reserves, seizing more collateral than the debt repaid and repeating across accounts. The liquidation math and the solvency check disagreed about the account's state. https://rekt.news/euler-rekt
2. **Inverse Finance, 2022-04-02** (Ethereum, ~$15M). With INV collateral priced off a manipulable feed, the attacker borrowed DOLA to the cap and then let liquidation logic/value accounting turn the inflated collateral into a full extraction. https://rekt.news/inverse-finance-rekt
3. **Loopscale, 2025-04** (Solana, $5.8M). A rate/oracle mismatch let a borrower's position be valued incorrectly, so a loan could be drawn against collateral that was worth far less, leaving bad debt for the pool when the position was liquidated. Reported as oracle manipulation that the audits had flagged. https://rekt.news/loopscale-rekt
4. **Deus DAO, 2022-03** (BSC/Ethereum, ~$3M attacker profit). A price feed manipulation made positions liquidatable, and the liquidation mechanics let the attacker profit from users' forced sales (the "liquidation cascade" shape of this class). https://rekt.news/deus-dao-rekt
