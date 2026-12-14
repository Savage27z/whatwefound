# oracle.spot-reserve-manipulation

**When to look for this:** a price comes from AMM state read at call time — `getReserves()`, `slot0()`, `token.balanceOf(pool)`, `get_virtual_price()`, `getAmountsOut(1e18, path)` — and that price decides collateral value, borrowing power, liquidation, mint/burn ratio, or an LP-token valuation.

## Shape of the bug

The contract derives value from *instantaneous* pool state that any holder can move with one swap. Within a single transaction the attacker: flash-borrows, swaps to skew the pool (2x-1000x), exercises the protocol at the skewed price (deposit valued high, borrow against it, or liquidate someone whose collateral is now "low"), swaps back, repays. The pool ends where it started, so the price after the transaction looks normal; only the protocol's IOU is wrong. The same shape appears with LP tokens valued at `2*sqrt(k)/supply` (manipulable by donating one side), with Curve's `get_virtual_price`, and with a Uniswap V3 `slot0` tick read without a TWAP.

## Where it lives

- Lending markets using a `SimplePriceOracle`/`PriceOracle` that reads a Uniswap-V2 pair or Curve pool
- LP-collateral protocols: valuation via `getReserves` + `totalSupply` (Warp-style)
- Stablecoin/CDP mint: collateral ratio computed from pool reserves (Nirvana, Inverse)
- Perps/options settling against a spot AMM (Mango)
- Vaults computing `deposit`/`withdraw` rates from pool balances
- Any `priceOf()`/`getUnderlyingPrice()` that does not touch a TWAP

## Smell list

1. `IUniswapV2Pair(pair).getReserves()` inside a price/valuation function, with no TWAP and no check that the pool is the canonical one.
2. `token.balanceOf(pool)` used as a reserve — a direct `transfer()` (donation) changes it for free, no swap needed.
3. `2 * sqrt(reserve0 * reserve1) * price / lpTotalSupply` (fair-LP-price) as collateral value.
4. `ISwapRouter.quote`/`getAmountsOut(1e18, [token, weth])` used to value a position, i.e. the protocol asks the AMM "what is this worth if I dumped it right now".
5. Curve `get_virtual_price()` read in the same call path as a Curve `remove_liquidity` (see also `reentrancy.read-only`).
6. Uniswap-V3 `pool.slot0()`/`observe([0,0])` — a zero-length window is spot, not TWAP; `observe` reverts or returns garbage when `cardinality < 2`.
7. Liquidation bonus/threshold computed from the same manipulable value, so the attacker can *force* liquidations (liquidate-and-capture).
8. A "sanity" check comparing the manipulated price with itself (`price <= maxPrice`) instead of a second source or a deviation band.

## Grep / search strings

```bash
rg -n --glob '*.sol' 'getReserves\(\)|reserve0|reserve1|slot0\(\)|getVirtualPrice|get_virtual_price'
rg -n --glob '*.sol' 'balanceOf\(\s*(pool|pair|pairAddress)' 
rg -n --glob '*.sol' 'getAmountsOut|quote\(|sqrt\(.*reserve'
rg -n --glob '*.sol' 'latestAnswer|latestRoundData|observe\('
rg -n --glob '*.sol' -i 'function (get|fetch|consult)?[Pp]rice'
rg -n --glob '*.sol' 'deviation|twap|TWAP|timeWeighted'
```

## Invariants to break

1. `assert(borrowPower(account) == borrowPowerBefore)` after an attacker swaps the collateral pool 10x and back in the same transaction — borrow power must depend on quantity, not on momentary pool skew.
2. `assert(!isLiquidatable(victim))` for a victim whose debt/collateral did not change, across an arbitrary pool state.
3. `assert(collateralValue <= fairValue * (1 + maxDeviation))` where `fairValue` is a second, independent source.
4. `assert(lpValue(lpToken) <= min(token0Value, token1Value) * 2)` — an LP token can never be worth more than the underlying it can be redeemed for.

## Attack recipe

1. Identify the price function and the exact pool it reads (`cast call` the price function; the pool address is usually a constant).
2. Measure depth: `cast call pool 'getReserves()'`. Compute the swap needed to move the implied price by the factor the protocol must mis-value the position by (usually 2-50x is enough).
3. Flash-borrow the required token (see `flashloan.capital-amplification`) — a Balancer/Uniswap-V3 flash loan is free of upfront capital.
4. Swap into the pool to skew the price.
5. Execute the protocol action at the skewed price: `deposit` collateral, `borrow` max, or `liquidate(victim)`; repeat per pool since each action changes the health factor.
6. Swap back (or let arbitrageurs do it), repay the flash loan, and bridge/swap the profit. The victim position is left with bad debt that the protocol eats.

## False positives

- Price is a Chainlink/Pyth/RedStone feed (push oracle) with staleness checks — not manipulable in one block (but check the heartbeat, see `oracle.stale-price`).
- TWAP with a window ≥ 10 minutes and `cardinality` actually initialised; a single-block skew cannot move it materially.
- The value is used only for *display* or for a bounded fee within `[min, max]` clamps.
- The pool is a stableswap with an invariant that a single-sided swap cannot move more than the protocol's tolerance *and* the code enforces a deviation bound against a second source.
- The read happens after all user-facing effects, so the manipulated value is never used for a decision in the same transaction.

## Confirmed examples

1. **Harvest Finance, 2020-10-26** (Ethereum, ~$24M). The fUSDT/fUSDC strategies priced Curve LP shares from the pool's instantaneous balances; the attacker flash-borrowed, dumped into the Curve pool to move the per-share price, deposited/withdrew at the manipulated valuation, and unwound. https://rekt.news/harvest-finance-rekt
2. **Warp Finance, 2020-12-17** (Ethereum, ~$7.7M). Collateral LP tokens were valued via the Uniswap pair's `getReserves` and `totalSupply`; the attacker used a flash loan to skew one side of the pair, borrowed against the inflated LP value, and defaulted. https://rekt.news/warp-finance-rekt
3. **Mango Markets, 2022-10-11** (Solana, ~$116M). The attacker took a large long on MNGO-PERP across two accounts, then bought MNGO spot on thin venues to spike the oracle price the perp marked against, and withdrew against the inflated unrealised PnL. https://rekt.news/mango-markets-rekt
4. **Inverse Finance, 2022-04-02** (Ethereum, ~$15M). INV collateral was priced by a Chainlink feed whose source liquidity was thin enough to move with a flash loan; `borrow` then lent against the spiked collateral. https://rekt.news/inverse-finance-rekt
