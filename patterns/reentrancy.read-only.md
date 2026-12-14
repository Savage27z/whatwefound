# reentrancy.read-only

**When to look for this:** a `view` function (`getRate`, `getVirtualPrice`, `pricePerShare`, `totalAssets`, `getReserves`, `isSolvent`) is consumed by a *second* protocol, and the pool it reads is in the middle of a flash loan / callback. No state is mutated — the exploit is that a read is served while the pool is temporarily inconsistent.

## Shape of the bug

Balancer/Curve/Uniswap pools keep their invariant in two places: the actual token balances and the "virtual"/cached price (`totalSupply`, `_storedRate`, `get_virtual_price()`). During a `flashLoan` or a `joinPool`/`exitPool` the tokens leave the pool *before* the invariant is restored, and a `view` that derives value from those balances returns a rate that no honest state ever produces. A lending market that trusts `pool.getRate()` as collateral value can then be made to accept an inflated collateral, borrow against it, and leave bad debt. The tell is that the *victim* contract is a pure consumer: it has no callback of its own, so a normal reentrancy audit of the lender finds nothing.

## Where it lives

- Balancer `getRate()`/`getPoolTokens()` consumers (the 2023 wave: Sturdy, Conic, Sentiment)
- Curve `get_virtual_price()` consumers during `remove_liquidity` / `exchange`
- Uniswap V3 `observe`/`slot0` consumers during a flash swap
- ERC-4626 `totalAssets()` of a vault mid-`harvest` (assets pulled out by the strategy)
- Any `isSolvent()`/`healthFactor()` view used by an *external* liquidator or aggregator

## Smell list

1. A price oracle adapter that calls `pool.getRate()`, `pool.get_virtual_price()`, `vault.totalAssets()` with no `require(poolStateSane)` / no TWAP.
2. No non-reentrancy gate on the *consumer* — the consumer cannot detect it is being read mid-callback.
3. The pool exposes `flashLoan`/`flashLoanRecipient`/`uniswapV3FlashCallback` and the consumer prices the LP token at the pre/post state.
4. `getRate()` implemented from `balanceOf(this)` while `totalSupply` is not yet updated in the same transaction.
5. A consumer that reads the same block's spot exactly once (no caching, no deviation check against the previous stored price).
6. Adapter has a `lastGoodPrice` in storage but does not require `|new - lastGood| <= maxDev` before use.
7. `view` functions that revert during callbacks in the *pool* but the consumer does not catch it — a DoS rather than theft variant.

## Grep / search strings

```bash
rg -n --glob '*.sol' 'getRate\(\)|get_virtual_price|getPoolTokens|getReserves\(\)|slot0\(\)'
rg -n --glob '*.sol' 'totalAssets\(\)' | rg -i 'oracle|price|collat'
rg -n --glob '*.sol' 'flashLoan|flashLoanRecipient|uniswapV3FlashCallback|receiveFlashLoan'
rg -n --glob '*.sol' 'maxDeviation|lastGoodPrice|deviationThreshold'
```

## Invariants to break

1. `assert(collateralValue(account) <= storedValue * (1 + maxDev))` — the consumer must reject a rate that diverged from the last accepted one by more than the band.
2. `assert(!canBorrow())` while `pool.flashFee..` an active flash loan is in progress (state a global `flashLoanActive` in the pool and assert the consumer reverts).
3. `assert(redeemableValue(lp) >= debtValue)` measured with `previewRedeem` **after** the callback returns, not during it.
4. `assert(rate_after_callback == rate_before_callback)` within dust — a flash loan must not change the pool's reported rate once settled.

## Attack recipe

1. Identify a lender/aggregator that prices an LP or vault share via a `view` on a pool that supports flash loans or callbacks.
2. Take a flash loan from that pool (or from any pool whose callback you control while the victim pool is mid-operation) to create the inconsistent state — often the simplest version is: flash-borrow from the *same* pool whose `getRate()` is read, which temporarily removes tokens and moves the rate.
3. In the callback, call the consumer: `deposit` the (now over-valued) LP as collateral, `borrow` the maximum.
4. Repay the flash loan; the pool settles back to a normal rate while the consumer's loan is now unbacked.
5. Do not repay the consumer loan; the loss is bad debt on the lender's depositors.

## False positives

- The consumer TWAPs the rate, or caches it and applies a deviation band (`require(diff <= maxDev)`), or requires `pool.getRate()` to be unchanged for N blocks.
- The pool does not offer flash loans/callbacks in the same transaction (e.g. `flashLoan` disabled, or the LP's `totalSupply` is snapshotted at the epoch boundary and the exploit window does not exist).
- The consumer uses `previewRedeem`-style accounting that the pool itself reverts on during callbacks (Balancer's `_ensureNotInVaultContext`).
- The rate read is for display only.

## Confirmed examples

1. **Sturdy Finance, 2023-06-12** (Ethereum, $800k). The market priced `b-stETH-STABLE` with Balancer's `getRate()`. The attacker took a Balancer flash loan whose callback left `getRate()` inflated, borrowed against the inflated collateral, and repaid the flash loan — leaving the market with bad debt. https://rekt.news/sturdy-rekt
2. **Conic Finance, 2023-07-21** (Ethereum, $4.2M). The omnipool priced Curve LP positions with `get_virtual_price()` while a Curve pool was mid-transaction; two such incidents (ETH and crvUSD pools) drained the omnipools. https://rekt.news/conic-finance-rekt
3. **SWC-107** adjacent reference — the "read-only" variant is described in OpenZeppelin's reentrancy guidance: reads from a contract that is mid-external-call can be stale even though nothing is mutated in the reader's own storage. https://docs.openzeppelin.com/contracts/4.x/api/security
