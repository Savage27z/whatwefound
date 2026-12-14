# oracle.stale-price

**When to look for this:** `latestRoundData()` is destructured and only `answer` is used; or the protocol keeps its own `lastPrice`/`price` storage written by a keeper role; or the deployment targets an L2 — and nothing in the borrow/liquidate path compares a timestamp against a heartbeat.

## Shape of the bug

A price that is no longer true is still accepted. Three concrete variants: (a) Chainlink `latestRoundData()` is read as `(, int256 answer, , , ) = feed.latestRoundData()`, so `updatedAt`, `answeredInRound` and negative/zero answers are ignored — a feed that paused, a round that was never answered, or a market that gapped 40% still prices collateral; (b) the protocol stores a price pushed by its own keeper and every read path lacks `require(block.timestamp - lastUpdate <= HEARTBEAT)`, so a dead keeper freezes the market at an old price while arbitrage moves the real price; (c) on Optimism/Arbitrum/Base the L2 sequencer-uptime feed is not consulted, so during a sequencer outage every action is priced from the last pre-outage answer, and the first block after recovery executes all queued liquidations and borrows at the stale price. A fourth variant is `answeredInRound < roundId`, which means the answer is from an older round.

## Where it lives

- Any `Chainlink`/`AggregatorV3Interface` consumer: `getUnderlyingPrice`, `_getPrice`, `assetPrice`
- Keeper-pushed oracles (`setPrice` with `onlyKeeper`) with no expiry
- L2 deployments: Optimism, Arbitrum, Base, zkSync, Linea (sequencer uptime feed exists and is usually not wired)
- Pyth/RedStone read paths that ignore `publishTime` / `maxPriceAge`
- TWAP oracles whose observation window is longer than the protocol's liquidation delay (a "stale by design" TWAP)

## Smell list

1. `(, int256 answer, , , ) = ...latestRoundData()` — `updatedAt` discarded.
2. No `require(updatedAt != 0 && block.timestamp - updatedAt <= HEARTBEAT)` anywhere in the price path.
3. `answeredInRound` not compared with `roundId` (the answer may come from a previous round).
4. `answer <= 0` not rejected (Chainlink returns `int256`; a `uint256(answer)` cast of `-1` yields `2**256-1`).
5. `require(answer > 0)` present but no upper/lower sanity band and no deviation check against a second feed.
6. `HEARTBEAT` constant set to a value larger than the feed's actual heartbeat (e.g. `1 days` for a 1-hour feed).
7. Keeper-written `price` storage with no `lastUpdate` field at all — staleness is structurally unrepresentable.
8. On an L2, no `ISequencerUptimeFeed(sequencerFeed).latestRoundData()` check, or the check compares `startedAt` with `block.timestamp` rather than requiring `block.timestamp - startedAt > GRACE_PERIOD`.
9. Pyth `Price.publishTime` ignored; `getPriceUnsafe` used where `getPriceNoOlderThan` exists.

## Grep / search strings

```bash
rg -n --glob '*.sol' 'latestRoundData\(\)'
rg -n --glob '*.sol' 'latestAnswer\(\)'
rg -n --glob '*.sol' 'updatedAt|answeredInRound|publishTime|maxPriceAge'
rg -n --glob '*.sol' 'HEARTBEAT|heartbeat|STALE|stale'
rg -n --glob '*.sol' 'SequencerUptime|sequencerUptimeFeed|isSequencerUp'
rg -n --glob '*.sol' 'function setPrice|onlyKeeper|lastUpdate'
```

## Invariants to break

1. `assert(!canBorrow(account))` and `assert(!canLiquidate(account))` whenever `block.timestamp - feedUpdatedAt > HEARTBEAT` (warp the clock past the heartbeat and assert every economic entrypoint reverts).
2. `assert(price > 0 && answeredInRound >= roundId)` for every accepted price read.
3. On L2: `assert(!canOperate())` while the sequencer has been down for less than the grace period after restart.
4. `assert(equity(account) <= equityBefore * (1 + maxDeviation))` — a price jump larger than the deviation band must force a pause, not a liquidation cascade.

## Attack recipe

1. Find the price function and the feed id; read `latestRoundData()` on-chain and record `updatedAt` versus `block.timestamp`. A large gap with the market still open is the finding.
2. Choose the direction: if the stale price is *above* the market, deposit that collateral and borrow to the max against it (profit = inflated borrow − real value). If it is *below*, buy the collateral on the open market and liquidate the protocol's or users' positions at the stale (low) price.
3. For the keeper-pushed variant: wait for (or cause) the keeper to stop, then act in the window; for the L2 variant, queue the borrow/liquidate as the first transaction after sequencer restart (front-run the price refresh in the first post-restart block).
4. Repay any flash loan, unwind the position, and exit the borrowed asset before the keeper/feed corrects.

## False positives

- `updatedAt` is checked in a base contract or in the feed wrapper (`getPriceNoOlderThan` for Pyth, `OracleLib` from Solmate/Solady which reverts on staleness).
- The feed is a same-block-push oracle (protocol's own `setPrice` called in the same transaction as the borrow, e.g. an update-then-act multicall) — then staleness is bounded by the transaction.
- The priced asset is only used for a non-economic display value, or every consumer clamps to `[minAnswer, maxAnswer]`.
- `HEARTBEAT` matches the feed's published heartbeat and the market has an independent circuit breaker on large moves.

## Confirmed examples

1. **Moonwell, 2024/2025** (Base, $1.78M bad debt). A misconfigured cbETH oracle — a wrongly composed/updated feed — priced cbETH at $1.12 instead of roughly $2,200. Liquidation bots immediately seized 1,096 cbETH against debt that was never actually underwater, leaving the market with bad debt. The lesson for this class: the protocol accepted an answer with no deviation/sanity band against any second source. https://rekt.news/moonwell-rekt
2. **Chainlink `latestRoundData` reference** — the interface returns `(roundId, answer, startedAt, updatedAt, answeredInRound)`; every production consumer must gate on `updatedAt`, `answeredInRound` and `answer > 0`. Documented here and used as the canonical check list for this class: https://docs.chain.link/data-feeds
3. **Pyth `getPriceNoOlderThan`** — the documented alternative to `getPriceUnsafe`; using the latter without comparing `publishTime` is the same staleness bug for pull oracles. https://docs.pyth.network/price-feeds

*Note: I could not verify a second named mainnet incident whose published root cause is unambiguously "stale feed accepted" (several widely discussed cases are disputed between oracle staleness and oracle-source manipulation). The two references above are verified documentation, not incidents.*
