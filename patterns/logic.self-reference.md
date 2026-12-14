# logic.self-reference

**When to look for this:** the protocol's solvency or health check compares two numbers that are derived from the *same* asset — its own token as collateral for a loan of itself, an LP token that contains the borrowed asset, an oracle that prices X using a pool holding X, or a market that reads another market's state that it also writes.

## Shape of the bug

The check that is supposed to prove solvency is circular. Concretely: (a) `isSolvent(account)` computes `collateralValue >= debtValue` where collateral and debt are the *same* token or two wrappers of one balance, so any change in the underlying moves both sides by the same factor and the ratio is unchanged — a flash loan can therefore satisfy the check while extracting value *outside* the position (Platypus: the solvency check counted the same USP balance on both sides); (b) collateral is an LP token whose underlying includes the borrow asset, so borrowing reduces the collateral's own value only after the fact; (c) the price for X is computed from a pool that holds X, making `price(X)` a function of the attacker's own deposit; (d) two markets each treat the other's receipt token as collateral (mutual recursion), so a deposit in A inflates B's collateral and vice versa.

## Where it lives

- Stablecoin/CDP systems where the LP token of the protocol's own pool is eligible collateral
- MasterPlatypus/Sonne/Hundred-style "borrow the same asset you deposited" markets
- Isolated pairs where `collateral == borrow` is not explicitly rejected
- Oracle adapters that price a token from its own pool (`price = f(reserveA, reserveB)`)
- Cross-margin engines where the debt asset can also be posted as collateral
- Recursive "vault of vault" collateral (vault token accepted as collateral in the vault's own lending market)

## Smell list

1. `require(collateralToken != borrowToken)` absent in `borrow`/`depositCollateral`.
2. `solvent = collateral >= debt` where both sides are denominated in the same token with no independent price.
3. LP token accepted as collateral while the borrow asset is one of the LP's constituents (single-sided LP).
4. Oracle for token T computed from a pool whose reserves include T and the protocol's own stable/LP.
5. Receipt tokens (aToken/cToken/USP) used as collateral in the same market that mints them.
6. Two markets whose `getCash()`/`totalBorrows` feed each other's price or health calculation.
7. A `deposit`+`borrow` path with no cooldown, so a flash loan can be deposited and borrowed against in one transaction.
8. Health factor computed as a ratio of two values that share a common factor (both derived from `totalSupply`), making the ratio constant.

## Grep / search strings

```bash
rg -n --glob '*.sol' 'function (borrow|depositCollateral|isSolvent|isHealthy|healthFactor|checkHealth)'
rg -n --glob '*.sol' 'collateralToken\s*==\s*borrowToken|collateral\s*==\s*debt|sameAsset'
rg -n --glob '*.sol' 'LP|pair|lpToken' | rg -i 'collater|oracle|price'
rg -n --glob '*.sol' 'getCash\(\)|totalBorrows|exchangeRate'  # market reading itself
rg -n --glob '*.sol' 'price\s*=.*getReserves|price\s*=.*balanceOf'
```

## Invariants to break

1. `assert(borrowPower(account) == 0)` when collateral and debt are the same asset (the position's real net value is zero, so borrow power must be zero).
2. `assert(equity(account) <= sumExternalAssets(account))` — no account may claim more value than it holds from *independent* sources.
3. `assert(totalCollateralValue >= totalDebtValue)` across a flash-loan-sized deposit+borrow round trip.
4. `assert(priceOfToken0` is not affected by `balanceOf(pool)` of token0 in a way that lets one deposit move it by > maxDeviation`)`.

## Attack recipe

1. Confirm the circular pair: the same token/asset (or two representations) is on both sides of the health check.
2. Flash-borrow the asset. Deposit it as collateral, then borrow the *same* asset (or the protocol's stablecoin) against it. The health check passes because both sides moved together.
3. Withdraw the flash loan's principal from the position — the deposited collateral now backs a debt that the attacker does not intend to repay, while the borrowed asset is in the attacker's hands.
4. Swap/withdraw the borrowed asset to a different venue and keep it; leave the position for the protocol to liquidate (its collateral is worth exactly the debt, so the bad debt falls on the pool's other users, plus any subsidy/bonus the pool adds).
5. Repeat while `borrowPower > 0`; in the LP variant, mint the maximum stablecoin against the protocol's own LP and dump it.

## False positives

- The market explicitly rejects `collateral == borrow` (`require(collateral != borrow)`) or applies a zero collateral factor to the debt asset.
- The health check uses two independent oracle feeds, so the shared factor is not shared after normalisation.
- The receipt token is not accepted as collateral in its own market (checked in `_supportMarket`/`enterMarket`).
- The LP token's underlying does not include the borrow asset (a genuine cross-asset pair).
- There is a same-block cooldown/deposit lock that makes the round trip impossible in one transaction.

## Confirmed examples

1. **Platypus Finance, 2023-02-16** (Avalanche, $8.5M). The `MasterPlatypus` solvency check for the USP stablecoin used the same asset (USP) on both the collateral and the debt side: the attacker flash-loaned, deposited LP/USP and borrowed the stablecoin against a position that was self-referential, and walked away with the borrowed USP while the pool absorbed the loss. https://rekt.news/platypus-finance-rekt
2. **Euler Finance, 2023-03-13** (Ethereum, $197M). The attacker was both the depositor and the liquidator of a leveraged position: `donateToReserves` moved the account's own collateral into reserves so the liquidation check saw a shortfall that the attacker then "repaid" with a flash loan, seizing collateral that exceeded the debt — a self-referential deposit/liquidate loop. https://rekt.news/euler-rekt
3. **Mango Markets, 2022-10-11** (Solana, $116M). Two accounts controlled by the attacker traded against each other to mark an unrealised profit on MNGO-PERP; the margin engine valued the attacker's own trades as collateral, letting them withdraw against self-generated PnL. https://rekt.news/mango-markets-rekt
