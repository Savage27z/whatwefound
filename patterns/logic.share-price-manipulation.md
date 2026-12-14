# logic.share-price-manipulation

**When to look for this:** a protocol *reads* someone else's vault price — `convertToAssets(1e18)`, `pricePerShare()`, `getRate()`, `exchangeRateStored()`, a Curve LP `get_virtual_price()` — and uses it as collateral value, a borrow limit, or an LP-reward weight. Also when a vault's own price is moved by a deposit/withdraw pair in the same block.

## Shape of the bug

The share price of a pool is `assets / supply` where `assets` is read live (balances, `totalAssets()`, `get_virtual_price()`), so it can be moved *inside a transaction* and read by a consumer before it settles. Two exploitation levers: (1) **external consumer** — protocol B trusts protocol A's `pricePerShare()`; the attacker makes A's price momentarily high (donate/skew/withdraw-fees) and borrows against it in B, or makes it low and buys the shares cheap from a victim; (2) **timing** — the attacker deposits immediately before a fee/reward distribution is realised in the price (harvest, `totalAssets` update) and withdraws immediately after, capturing a share of fees earned by other depositors over a long period ("fee sandwich"). A third variant: the share price includes unrecoverable or non-transferable assets, so `convertToAssets` overstates what a redeemer actually receives.

## Where it lives

- Lending markets that accept LP tokens / yield-bearing tokens as collateral (cToken-based price oracles, `getUnderlyingPrice` for an LP)
- Vault-of-vault "strategist" contracts that read `vault.pricePerShare()`
- Index/NFT staking systems weighting by `shareValue`
- Metapools that price LP tokens of another pool
- Vaults whose `totalAssets` includes `balanceOf(this)` and where `harvest`/`report` realises profit at a single block
- Anything using a `rewardsPerShare` or `accumulator` that is committed on a schedule

## Smell list

1. `vault.getPricePerFullShare()` / `convertToAssets(1e18)` used inside a price oracle with no TWAP or minimum-liquidity check.
2. A deposit path with no lock/min-hold while `totalAssets` is updated only on `harvest`, so fees accrued between harvests are distributed to whoever deposits pre-harvest.
3. `totalAssets` includes tokens held but not withdrawable (locked rewards, unbonding) — the price overstates redeemable value.
4. Price computed as `assets / supply` where `assets` is `balanceOf(this)`: donation moves it (see also `oracle.inflation-attack`).
5. Direct-read pattern: LP token price = `2 * sqrt(k) / supply` or `pool.get_virtual_price()` (Curve) — manipulable *and* reentrancy-readable.
6. `withdrawFees`/`collectFees` that can be called just before a price read, leaving a temporarily thin `assets`.
7. A cooldown/epoch check that keys on `shares` transfer time, which an attacker can reset by transferring shares between their own accounts.
8. `convertToAssets` used as a *liquidation* threshold so the attacker can force a liquidatable state by moving the price down.

## Grep / search strings

```bash
rg -n --glob '*.sol' 'pricePerShare|getPricePerFullShare|pricePerShare\(\)|convertToAssets\(1e18|getRate\('
rg -n --glob '*.sol' 'get_virtual_price|getVirtualPrice|sqrt\(.*\*'
rg -n --glob '*.sol' 'exchangeRateStored|exchangeRateCurrent'
rg -n --glob '*.sol' 'function (harvest|report|collectFees|withdrawFees)\('
rg -n --glob '*.sol' 'totalAssets|totalUnderlying' | rg -v 'test|mock'
rg -n --glob '*.sol' 'cooldown|lockTime|lastDeposit'
```

## Invariants to break

1. `assert(collateralValue(account) <= redeemableValue(lpTokens))` — the price used for borrowing must not exceed what the shares actually redeem for right now (`previewRedeem` after fees and locks).
2. `assert(pricePerShare` is unchanged by a `deposit`+`withdraw` round trip in the same block)`, or at worst decreases by ≤ fees.
3. `assert(feeIncome(newDepositor) == 0)` for a deposit made one block before `harvest` — freshly deposited capital must not capture accumulated fees.
4. `assert(!canLiquidate(victim))` when only the *reported* price changed and the pool's real reserves did not.

## Attack recipe

1. Identify the consumer that reads the price, and confirm the read is not TWAP'd or sanity-bounded (`previewRedeem` vs `convertToAssets` difference is a strong tell).
2. Measure the cost of moving `pricePerShare` by the required factor: donation needed = `Δprice * supply`; or `withdrawFees` to push it down.
3. Move the price, then exercise the consumer in the same transaction: `borrow` at the inflated value, `liquidate` at the deflated value, or `mint` shares at the deflated price.
4. Undo the price move (withdraw the donation / repay the fee pull), leaving the consumer holding an under-collateralised position or the victim's shares bought cheap.
5. For the fee-sandwich variant: `deposit` large in block N (just before the keeper's `harvest`), `withdraw` in block N+1 — the harvest's fee realisation is split pro-rata, so the attacker takes a share of fees they did not earn. Repeat with a flash loan.

## False positives

- The consumer uses `previewRedeem`/`previewWithdraw` (which account for fees and locks) or a TWAP of `pricePerShare`.
- The vault enforces a deposit lock/cooldown longer than the harvest interval, or fees accrue continuously in the price (no step function to sandwich).
- Liquidity/lockup bounds the manipulation cost above the extractable value.
- The price is used only for display or for a bounded interest-rate curve.

## Confirmed examples

1. **Sturdy Finance, 2023-06-12** (Ethereum, $800k). The market priced a Balancer `b-stETH-STABLE` LP whose `getRate()`/virtual supply could be moved inside the callback of a Balancer flash loan; the attacker inflated the LP price, borrowed against it, and left bad debt. The vulnerable read is exactly "external protocol reads a manipulable share price". https://rekt.news/sturdy-rekt
2. **Conic Finance, 2023-07-21** (Ethereum, $4.2M across two incidents). The crvUSD/ETH omnipools priced Curve LP tokens via `get_virtual_price()` while a Curve pool was mid-transaction, so the LP value could be inflated and used to drain the omnipool. https://rekt.news/conic-finance-rekt
3. **Moonwell, 2024/2025** (Base, $1.78M bad debt): a composed cbETH price of $1.12 let liquidation bots treat healthy positions as liquidatable — the reported share/asset price was accepted as truth with no band against a second source. https://rekt.news/moonwell-rekt
