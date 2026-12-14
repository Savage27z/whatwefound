# AMM / DEX

Covers constant-product pools, stableswap (Curve `get_virtual_price` style), concentrated
liquidity (Uniswap V3 / Kyber Elastic / Algebra ticks), and the routers/aggregators in front
of them. The defining property: **the pool's price is its balances**, so the pool is both
the asset store and the price oracle. Value leaks wherever one contract reads that price and
another writes it, especially mid-transaction.

## Threat model

| Actor | Capital | Txs | Goal |
|---|---|---|---|
| Arbitrage searcher | flashloan, fee only | 1 | Distort reserves, get a *third* contract to price against the distorted pool, unwind in the same tx |
| Sandwich/JIT searcher | flashloan | 2 (in one bundle) | Insert a swap before a victim, reverse after; or add liquidity for one block to capture the victim's fees |
| First LP | 1 wei + 1 transfer | 2 | Donate to the pool, set `totalSupply == 1`, make the next LP mint 0 shares |
| Router attacker | call data only | 1 | Pass an attacker-controlled "pool" in the swap path, or a `tokenOut` that is a rebasing/hook token |
| Pool creator | config only | 1 | Deploy a pool with a custom curve/decimals where the invariant check is skipped |
| Pool admin | upgrade/param | 1 | Change fee, pause, or migrate reserves while LPs are exposed |

The critical distinction: **an AMM's own slippage loss to traders is not a bug** (LPs sell
optionality; that is the product). A finding exists when an *unprivileged* party takes value
from LPs **without bearing price risk**, i.e. deterministic extraction in a single tx.

Sources: https://github.com/transmissions11/solcurity ; https://docs.soliditylang.org/en/latest/security-considerations.html

## Asset flow map

```
LP --tokenA/tokenB--> pool reserves (token.balanceOf(pool))
                        |
                        |---> trader out (swap), fee retained as reserve growth
                        |---> flash-swap callback: tokens leave BEFORE the repayment check
                        v
                   LP token supply  (mint/burn is the only legit way reserves move)
                        |
                        v
   external protocols read getReserves()/get_virtual_price()/slot0() as a *price*
```

Two structural facts that generate most findings:
1. **Tokens leave before they return.** Every callback-style swap (Uniswap V2 `flashSwap`,
   V3 `flash`, Curve `exchange` into an ETH pool) has a window where reserves are inconsistent
   with what an external reader would think. Any protocol that reads the pool during that
   window (or is composable with an ETH-receiving callback) sees a price that lasts
   milliseconds — this is `reentrancy.read-only`.
2. **LP token price is derived, not stored.** `priceLP = 2 * reserve / totalSupply` grows
   when reserves are donated. Any lender accepting LP tokens as collateral prices it from
   reserves, so a donation *is* a collateral-inflation primitive.

## The 12 questions that find most criticals here

1. **Can the reserves be read while a swap is in flight?** List every external call made
   before the reserve/`slot0` update (ERC20 transfers to hook tokens, ETH `call{value:}`,
   `flash` callbacks). If `getReserves()` is publicly readable and unguarded during those
   windows, any protocol treating the pool as an oracle is exploitable in one tx.
2. **Does the pool have a first-depositor guard?** `if (totalSupply == 0) mint(MINIMUM_LIQUIDITY)`
   present in the fork? With `totalSupply == 1` and no lock, `k` inflation makes the next
   LP's `sqrt(x*y) - liquidity` round to 0.
3. **Is `amountOut` computed from balances or from declared reserves?** If from
   `balanceOf(pool)` deltas, a rebasing or fee-on-transfer token changes the price between
   `reserveIn` and `balanceIn`; if from `getReserves()`, `skim()` becomes a free price move.
4. **Can `skim`/`sync` be reached by anyone?** Classic V2 `skim` recovers forced balances;
   the same function is the donation primitive for `reentrancy.read-only` consumers and
   for LP-collateral inflation. Check who can call it and whether a donation changes any
   derived price read by a *third* contract in the same tx.
5. **In concentrated liquidity, can a swap cross a tick with `liquidity == 0` and still
   charge the wrong amount?** Trace `computeSwapStep` for `liquidityNextLiquidity` /
   `amountRemainingLessFee` edge cases at exact-boundary `sqrtPriceLimit`. Kyber Elastic's
   2023 loss was this class: a sequence of swaps across ticks paid out more than the pool's
   own accounting said it had.
6. **Does the router verify the pool came from the factory?** `factory.getPair(a,b) == pair`
   and `pair.token0()/token1()` must be asserted. Otherwise `swapExactTokensForTokens` accepts
   an attacker contract that reports infinite reserves.
7. **Is `minAmountOut` applied to the *received* amount?** Compare `balanceBefore/After` on
   the recipient, not the pool's return value. A token that skims 5% on transfer makes the
   router's `amountOut` check vacuously true while the user receives less.
8. **Can `tokenIn == tokenOut` or a duplicate path element reach the swap loop?** Duplicate
   hops let a user pay the fee twice and, in some forks, mint LP shares against the same
   token on both sides.
9. **Does the pool's `swap` update `reserve0/reserve1` *after* the transfer out?** If the
   update happens before the callback repayment, the next swap inside the callback prices
   against already-decremented reserves and under-charges.
10. **Are stableswap amplification/`A` changes callable while a swap is in flight, or without
    a ramp?** `get_virtual_price()` must be monotonically non-decreasing except for admin
    `remove_liquidity` — an attacker who can make it dip can borrow against a temporarily
    cheap LP token.
11. **Does the pool accept rebasing tokens (stETH, AMPL, aTokens) without an
    `internalBalance` accounting split?** Then `balanceOf` drifts from accounting and
    either `swap` reverts forever or donates to the next swapper.
12. **Is the pool's fee applied to `amountIn` before or after the reserve update, and does
    `k` ever decrease?** Instrument `k` across a fuzzed swap sequence: `k_after < k_before`
    outside of integer-division rounding by ≤ 1 wei is a critical.

Sources: https://secureum.substack.com/ ; https://github.com/coral-xyz/sealevel-attacks (for the Solana AMM equivalent)

## Invariant catalogue

```solidity
// I1 — constant product never decreases (fees only ever grow k)
assert(reserve0_after * reserve1_after >= reserve0_before * reserve1_before);   // tolerance: 1 wei per swap

// I2 — declared reserves equal actual token custody, outside an in-flight callback
assert(reserve0 == token0.balanceOf(pool) - pendingFlashDebt0);

// I3 — LP shares are redeemable for exactly their proportional claim
for all lp: valueOf(shares) == shares * (reserve0 * p0 + reserve1 * p1) / totalSupply;

// I4 — a single tx cannot change the price consumed by a *third* contract by more than the
//      pool's own swap does; i.e. price seen by external reader at end == price after update
assert(readPrice(pool) == priceAfterLastUpdate(pool));   // holds only if the update is before any external call

// I5 — sum of concentrated-liquidity across ticks equals the pool's `liquidity` at slot0
assert(slot0.liquidity == sum(tickLiquidity over active ticks));

// I6 — nobody can obtain pool tokens for less than their reserve value
for all txs: tokensOut(tx) * price(tx) <= tokensIn(tx) + fees(tx) (+ rounding)

// I7 — LP token price is non-decreasing absent swaps
assert(lpPrice_after_donation == lpPrice_before_donation);  // FAILS by design on V2-shaped pools
```

I7 is meant to fail: the finding is not "donation changes the price" but "contract C prices
LP tokens from `balanceOf`, and `skim` is permissionless, so `donate → borrow → withdraw` is
a 1-tx loop". Name C.

## Known-loss table

| Bug class | Typical loss | Examples |
|---|---|---|
| Concentrated-liquidity tick/rounding accounting | full range liquidity, $10M–$50M | **KyberSwap Elastic** 2023-11, ~$48.8M |
| Read-only reentrancy on `get_virtual_price` | integration-specific, $1M–$70M | **JPEG'd / Convex-Curve** 2023-06; **Metronome** 2023-06; **Sentiment** 2023-04 (via Balancer `getRate`) |
| Compiler-level reentrancy-guard bypass | many pools at once | **Curve/Vyper 0.2.15 pools** 2023-07, ~$70M combined across victims |
| Router/calldata validation (fake pool, fake token) | one victim's swap, or a protocol integrating the router | **Platypus Finance** 2023-02, ~$8.5M (accounting/emergency-withdraw path) |
| LP-token price manipulation used as collateral | one lending market | **PancakeBunny** 2021-05, ~$45M (flashloan-manipulated LP price) |
| Fee-on-transfer / rebasing token accounting | bounded by pool, recurring | no single flagship event; appears in nearly every fork audit |

Sources: https://rekt.news/leaderboard/ ; https://github.com/SunWeb3Sec/DeFiHackLabs ; https://github.com/vyperlang/vyper/security

## Where reviewers waste time

- **Re-deriving the constant-product formula.** `getAmountOut` in a V2 fork is copied; the
  exploit is never there. Diff against upstream and read only the lines that differ.
- **TWAP accumulator overflow** (`price0CumulativeLast` wrapping) — a known, patched design;
  it only matters if a third contract reads the accumulator across a single block.
- **Sandwiching as a "finding".** Traders who submit without slippage get sandwiched on every
  DEX; that is out of scope unless the *protocol* supplies `amountOutMin`/`deadline` (e.g.
  hardcodes 0, or a keeper does the swap with no user bound). Report only the protocol-supplied
  default.
- **Fee tier / parameter spec mismatches** ("docs say 0.3%, code says 0.25%") — valid QA, not
  more, unless the fee accrues to the wrong party.
- **`permit`/ERC20Permit integration** in a router — low yield; the exploitable permit issues
  live in the token, not the router.
- **Reentrancy on `swap` in a pool with no callback** (pure ERC20 transfers). If both tokens
  are plain ERC20s, nonReentrant adds nothing and its absence is not a finding.

## Reportability test

**Critical** requires: attacker ends with strictly more value than they started *without
taking inventory risk* (same-tx or deterministic), and the value comes out of LP reserves or
a third protocol that trusted the pool. Include: the exact swap sequence, the reserve state
before/after, and `Δk < 0` or `ΣtokensOut > ΣtokensIn` with numbers.

**High** when the extraction is deterministic but capped by one pool's depth and the attacker
needs a flashloan fee only — i.e. still profitable, still a protocol invariant break.

**QA/informational** when: the loss requires the victim to supply a malicious token themselves;
the price move is revertible by a same-block arb (then it is a MEV/toxicity note, and the
"fix" is a TWAP or a minimum-liquidity requirement, not a patch); `k` decreases by ≤ 1 wei
per call and cannot be looped; or the "vulnerability" is that LPs can be arb'd, which is the
design.

**Rejected as "theoretical"** typically fails on step "who holds the distorted price at the
end of the tx" — if your PoC unwinds before any third contract reads it, there is no victim.
Write the PoC so the *victim contract* is the one that reads mid-callback.

Sources: https://immunefi.com/immunefi-vulnerability-severity-classification-system-v2-3/ ; https://docs.code4rena.com/awarding/judging-criteria/severity-categorization
