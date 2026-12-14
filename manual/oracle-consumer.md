# Oracle consumer

This is the playbook for protocols that *read* a price — not for oracle networks themselves.
It covers Chainlink aggregator consumers, Pyth/Switchboard consumers, custom TWAPs over
Uniswap/Curve/Balancer, and admin-fed prices. The defining property: **the price is an input
the protocol does not control, and it is used to move money in the same block**. Every
finding is a gap between what the caller assumes about that input and what the feed
guarantees.

## Threat model

| Actor | Capital | Txs | Goal |
|---|---|---|---|
| Pool manipulator | flashloan | 1 | Move the underlying spot pool so the protocol's derived price (spot, short TWAP, or LP-derived) is wrong at the moment its own check runs |
| Reporter manipulator | the feed's stake/dispute bond | 1–2 | Push a false value into a thin reporter set (Tellor/Pyth publisher with low conviction, Switchboard oracle) |
| Stale-price sniper | gas | 1 | Liquidate or borrow while the feed is stale *and* the true price has already moved |
| Sequencer-gap exploiter (L2) | gas | 1 | Act during the window after sequencer downtime before the L2 feed's `updatedAt` catches up |
| Round-gap exploiter | gas | 1 | Use a feed in the window between "answer posted" and "round finalised" (`answeredInRound < roundId`) |
| Admin-price abuser | role | 1 | Change a keeper-set price and act in the same block before users can react |

The framing that gets reports accepted: **not "the oracle is manipulable" but "this specific
call site uses price P at line L, and here is the transaction that makes P wrong while the
call site's own guard still passes".**

Sources: https://github.com/transmissions11/solcurity ; https://secureum.substack.com/

## Asset flow map

```
feed (Chainlink aggregator / Pyth / TWAP accumulator / admin)
   |  latestRoundData() -> (roundId, answer, startedAt, updatedAt, answeredInRound)
   v
protocol price adapter  ---- fallback / bounds / decimals normalisation
   v                        ^ (this is where 1e8 vs 1e18, and invert-vs-multiply, live)
health check / borrow limit / liquidation threshold / LP valuation
   v
value movement: collateral credit, liquidation seizure, mint, redeem
```

Four seams, ranked by how often they are the root cause:
1. **The adapter's decimals and units.** `answer` in 8 decimals; the protocol expects 18 and
   multiplies by `1e10`. An inverse pair (`ETH/USD` vs `USD/ETH`) silently inverts every
   downstream comparison.
2. **The freshness contract.** `updatedAt` ignored; `answeredInRound` ignored; L2 sequencer
   uptime feed ignored; heartbeat longer than the protocol assumes.
3. **The derivation.** `price = reserve1/reserve0` (spot), `2*sqrt(k)` (LP), or a TWAP whose
   window is shorter than the cost to move the pool for that window.
4. **The consumer's own bounds.** No `minAnswer/maxAnswer` clamp (circuit breaker), no
   deviation check against a second source, no `try/catch` fallback policy.

## The 12 questions that find most criticals here

1. **What is the exact expression that turns feed output into the number used for money?**
   Write it with decimals: `value = answer * 1e10 * amount / 1e18` for an 8-decimal feed.
   Anywhere `1e18` is hardcoded next to a feed, check the feed's actual decimals.
2. **Is `updatedAt` / `answeredInRound` checked, and against what heartbeat?** The check must
   be `block.timestamp - updatedAt <= heartbeat` where `heartbeat` matches the *feed's*
   documented heartbeat, not a guess. Missing this is `oracle.stale-price`.
3. **Is the price derived from a pool the caller can move?** For a TWAP: what is the
   observation window (`period`), what is the pool's depth, and can the attacker hold the
   distortion for the whole window? Cost to hold ≈ `depth × priceImpact × window/blockTime`
   in borrow+swap fees — if that is less than the borrow limit it unlocks, the finding is real.
4. **Does the protocol use spot reserves anywhere "just for a sanity check"?** A spot read used
   as a *bound* (`require(spot within 5% of twap)`) is itself a manipulation surface: the
   attacker moves the bound, not the price.
5. **On L2, is `sequencerUptimeFeed` consulted with a grace period?** The check is
   `answer == 0 && startedAt + gracePeriod < now`; "sequencer is up now" is not enough — the
   price right after an outage lags the true price.
6. **Is `minAnswer`/`maxAnswer` clamped?** Chainlink's circuit breaker can freeze a price at the
   min/max for a depegged asset (the classic "price floor" bug); a protocol that accepts
   `answer == minAnswer` liquidates everyone at the floor. Grep for the aggregator's
   `minAnswer()`.
7. **Is the same price read twice in one transaction with different results?** Two
   `latestRoundData()` calls (one in `isLiquidatable`, one in `liquidate`) can straddle a round
   update. Snapshot once, pass it down.
8. **Is there a fallback, and can the fallback be forced?** A `try/catch` that falls back to a
   spot price turns "feed unavailable" into "feed manipulable" — check the ordering of trust.
9. **Is the feed's address validation done (`decimals()` call, aggregator check)?** A
   `priceFeed` set through an admin function with no `latestRoundData` sanity call can be any
   contract; if the value is only set once at init, one wrong address is permanent.
10. **For LP/derived collateral, is the fair price from the underlying (Chainlink legs) or from
    the pool's own reserves?** The former is manipulation-resistant; the latter is the
    `2*sqrt(k)`/`reserve` class. If LP is priced from reserves, the exploit is a donation, not
    a swap.
11. **Does a price update require a push that the protocol can be front-run on?** An admin or
    keeper `setPrice()` that the attacker sees in the mempool is a free option: act on the
    old price first. If the update is not atomic with its effect, say so.
12. **Is a single feed reused across assets with different decimals/derivation?** `wstETH/ETH`
    used as `stETH/USD` (no rate multiplication), or `BTC` feed used for `WBTC` and `cbBTC`
    alike — the *pairing* is a finding when the derived asset has its own rate.

Sources: https://docs.chain.link/data-feeds/l2-sequencer-feeds ; https://secureum.substack.com/ (Oracle 201)

## Invariant catalogue

```solidity
// I1 — the price used for value transfer is fresh by the feed's own contract
assert(block.timestamp - updatedAt <= heartbeat[feed]);
assert(answeredInRound >= roundId);

// I2 — units are preserved across the adapter
assert(price8 * 1e10 == price18);                       // and: invertible pairs never swapped

// I3 — no single swap can move the credit granted by more than the protocol's bound
for all txs: |borrowLimitAfterSwap - borrowLimitBeforeSwap| <= maxDeviation;

// I4 — the price is bounded by a circuit breaker independent of the feed
assert(minAnswer < answer && answer < maxAnswer);

// I5 — a stale/unavailable feed reverts value-moving paths, never silently returns a default
assert(revertOnStale == true && defaultPrice == 0 => revert);

// I6 — liquidation uses the same snapshot as the health check
assert(liquidationPrice(tx) == healthCheckPrice(tx));

// I7 — L2: the sequencer was up for >= gracePeriod before the price is trusted
assert(now - sequencerUpAt >= gracePeriod);
```

I3 is the fuzz target: swap against the protocol's oracle pool in the same tx and assert the
max borrow does not move.

## Known-loss table

| Bug class | Typical loss | Examples |
|---|---|---|
| Spot/short-TWAP manipulation of collateral valuation | borrow limit, $5M–$120M | **Inverse Finance** 2022-04, ~$15.6M (INV spot); **Mango Markets** 2022-10, ~$114M (MNGO across 3 thin venues) |
| Thin-set push oracle (reporter can be bought) | minted debt, nominal $120M | **BonqDAO** 2023-02 (Tellor WALBT price pushed; BEUR minted) |
| Feed returns an inverted or unit-wrong value | uncapped | **Synthetix sKRW** 2019-06 (inverted feed on a near-zero-volume pair; published loss figures vary) |
| Stale price accepted by a lending fork | liquidation at a wrong price, pool shortfall | recurring in Compound/Aave forks; no single headline figure |
| Curve LP price (`get_virtual_price`) read mid-withdrawal | integration TVL | **JPEG'd / Convex** 2023-06; **Metronome** 2023-06; **Sentiment** 2023-04 |

Sources: https://rekt.news/leaderboard/ ; https://github.com/SunWeb3Sec/DeFiHackLabs

## Where reviewers waste time

- **"Chainlink could be wrong"** with no call site named. Medium at best, and most judges
  reject it as out-of-scope oracle risk.
- **Oracle-update gas/keeper design**, heartbeat tuning in docs, or the choice between
  Pyth and Chainlink.
- **Re-deriving `getPrice()`** in isolation. The finding lives at the *consumption* line: what
  the number is multiplied by.
- **Decimals comments** ("assumes 8 decimals") — unless the code is actually wrong for a
  configured feed; then it is the finding, and you must name the asset.
- **Rounding in the adapter** (1 wei) — the interesting rounding is at the liquidation
  threshold, not in the getter.
- **TWAP window length as a parameter complaint** — quantify instead: "window 30 min, pool
  depth $2M, borrow limit $50M ⇒ cost to hold the distortion is $X < $50M".

## Reportability test

**Critical**: a tx (or short bundle) moves the price used for a value transfer, and the
protocol's own guards (freshness, bounds, LTV) all pass. Must include the pool, the amount
needed to move it, and the value unlocked. If the price is admin-set, it is *not* critical —
that is "admin can do X".

**High**: stale acceptance that requires an external event (outage) to be reachable, with a
concrete liquidation/loss path.

**Medium**: missing sequencer check where the impact is a bounded window of wrong liquidation
prices; missing `minAnswer` clamp where the depeg is the trigger.

**QA**: no circuit breaker; single-source dependency; "oracle can be manipulated" without a
call site.

**Rejected as "theoretical"**: a price-move PoC that unwinds without a consumer reading it.
Make the *victim contract* execute the borrow/liquidation inside the manipulation tx, and
report the `Δ borrowLimit` as the impact.

Sources: https://immunefi.com/immunefi-vulnerability-severity-classification-system-v2-3/ ; https://docs.code4rena.com/awarding/judging-criteria/severity-categorization
