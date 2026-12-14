# Perps / Derivatives

Covers on-chain perpetual futures (vAMM, order-book, LP-counterparty / GLP-style), options
vaults, and synthetic-exposure markets. The defining property: **a position's value is a
function of a price the protocol does not control**, and settlement happens against a pool
(insurance fund / LP vault) that must be able to pay every winner at once.

## Threat model

| Actor | Capital | Txs | Goal |
|---|---|---|---|
| Leveraged attacker | margin only (self-funded, no flashloan needed) | 1–2 | Open a position, move the mark/index the protocol prices it with, close or self-liquidate at the distorted price |
| Two-account attacker | margin, spread across accounts | 1 | Long in A, short in B; manipulate price so A profits and B is abandoned (loss socialised to the insurance fund) |
| Keeper/searcher | gas | 1 | Be first to `liquidate`; if the protocol's `liquidate` also lets the caller choose the price or the close size, extract more than the keeper fee |
| Funding-rate farmer | margin, held positions | many | Skew open interest, collect funding from the counterparty side, then unwind |
| Oracle reporter | stake | 1 | Submit a false price to a thin reporter set (Tellor/Pyth/Switchboard with few signers) |
| LP into the counterparty vault | deposit | 1 | Front-run a wave of trader wins by withdrawing; or deposit after losses to buy in cheap |

Key structural point: **perps concentrate loss in the LP/insurance vault, not in a borrower's
collateral.** So the loss magnitude is "vault TVL" and the exploit does not need a flashloan
(the attacker's own margin is the capital, and it is returned).

Sources: https://github.com/transmissions11/solcurity ; https://secureum.substack.com/

## Asset flow map

```
trader margin --> perp vault (collateral custody, per-market)
                    |
                    |-- fundingRate accrual: longs <-> shorts, per-position timestamp
                    |-- PnL settlement: vault <-> trader, marked at index/mark price
                    |-- liquidation: position closed at mark, keeperFee out, remainder to insurance
                    v
              insurance fund --> absorbs deficits when collateral < loss (ADL / socialised)
                    ^
                    |
              LP vault (counterparty) --> earns fees + trader losses, pays trader wins
```

Where the accounting gets thin:
1. **Position size and margin are separate state.** `position.size` (notional), `position.collateral`
   (margin), `entryPrice`, `lastFundingTime`. Almost every perp critical is these four going
   out of sync (stale `lastFundingTime` after partial close → funding double-counted).
2. **PnL is realised at close, but credit is granted at open (via leverage) against
   *unrealised* PnL.** If unrealised profit can be withdrawn or used as margin before it is
   settled against the vault, the vault is short by exactly the withdrawn amount.
3. **The vault never stores a per-trader liability.** It stores one balance; traders' claims
   are computed on demand. Two claims computed from different prices in one block = double spend.

## The 12 questions that find most criticals here

1. **Can one transaction open and close at two different prices?** If `openPosition` marks at
   `indexPrice()` and `closePosition` marks at `markPrice()` (or the same function re-reads
   the oracle after a swap you control), a single tx with a price move in the middle is
   risk-free PnL. This is Mango's shape: the *collateral* was a perp whose mark came from a
   thin spot market.
2. **Is the mark price sourced from a venue whose depth is smaller than the position it
   prices?** Compare `markPrice` derivation (avg across N exchanges, median, TWAP) against
   the notional it can support. If `Σ(spot depth on oracle venues) << maxPositionSize`, the
   oracle is the exploit, not the contract.
3. **Is there a premium/impact cap between index and mark?** A cap (`mark ∈ [index*(1-x), index*(1+x)]`)
   plus a max-leverage-by-liquidity check is the standard defence; its absence is the finding.
4. **Is unrealised PnL withdrawable, or usable as margin for a new position?** If yes, and the
   price used to compute it is manipulable, the vault pays out before the loss is realised.
   Trace `withdraw` → `getAccountValue` → `unrealisedPnl`.
5. **Does `liquidate` require the position to be under-maintenance by the *mark* price, and
   is that the same price the vault will settle at?** Two prices (mark for the check, index
   for the settlement) lets a keeper liquidate healthy positions or settle at a better price
   than the check allowed.
6. **Can a position be liquidated twice?** Look for `position.size == 0` guards *after* the
   close, and for the keeper fee being paid before the size is zeroed. A double liquidation
   pays the fee twice out of the trader's margin, then the fund absorbs the gap.
7. **Is funding accrued exactly once per position per interval?** `lastFundingTime` must be
   updated on open, on size change, and on partial close, in the same function that pays
   funding. Partial close is the classic leak: it reduces size but not the funding checkpoint,
   so the remaining size re-charges an already-settled interval.
8. **Are longs and shorts guaranteed to net, or can the vault carry naked skew?** If
   `sum(longSize) != sum(shortSize)` and the difference is unhedged, a one-sided move
   bankrupts the vault — that is a design/incentive finding (reportable when reachable with
   ordinary trading in one direction).
9. **Does a fast oracle update with a large jump bypass the liquidation threshold entirely?**
   Check `liquidationPrice` derivation vs the price grid: if the jump between updates exceeds
   the maintenance margin, positions go from healthy to negative equity with no liquidation
   possible (and the insurance fund pays). Reportable when the jump is attacker-triggerable.
10. **Can the attacker choose `closeSize` or `price` in `liquidate` (partial liquidation)?**
    If the liquidator picks the seized amount, they take the maximum bonus and leave the
    position with negative equity.
11. **Is the insurance fund credited before the trader's loss is realised (or debited before
    the win is paid)?** Ordering here determines whether a single tx can drain the fund twice.
12. **Does the vault's share price include unrealised PnL of open positions?** If yes, and
    positions can be opened to manufacture PnL in one tx, the LP vault is depositable at the
    inflated price and withdrawable at the real one.

Sources: https://secureum.substack.com/ ; https://docs.code4rena.com/ (perps findings are the largest category in C4's derivatives reports)

## Invariant catalogue

```solidity
// I1 — the vault can pay every claim at the current price
assert(vaultBalance >= sum(collateral[u]) + sum(unrealisedPnl[u]) + protocolFeesOwed);

// I2 — open interest is accounted, not implied
assert(trackedLongSize == sum(size of long positions));
assert(trackedShortSize == sum(size of short positions));

// I3 — funding is paid, never minted: what longs pay is exactly what shorts receive
assert(sum(fundingPaidByLongs) == sum(fundingReceivedByShorts));   // tolerance: 0 (dust to fund)

// I4 — no position can be liquidated twice
for all u: liquidations(u, block.number) <= 1 unless position reopened with size > 0;

// I5 — a position's equity is non-negative after liquidation, or the fund is debited exactly once
assert(equityAfter(u) >= 0 || insuranceFundDelta == -equityAfter(u));

// I6 — mark price is bounded by index
assert(|mark - index| <= maxPremiumBps * index / 10_000);

// I7 — share price of the counterparty vault changes only via PnL settlement and fees
assert(vaultSharePrice_after(tx with no fills) == vaultSharePrice_before);
```

I7 is the one that catches "open a position with manufactured PnL, deposit, withdraw".

## Known-loss table

| Bug class | Typical loss | Examples |
|---|---|---|
| Mark/oracle price manipulation via thin spot venues | vault + all borrowable liquidity, $100M+ | **Mango Markets** 2022-10, ~$114M (MNGO-USDC perp marked off 3 thin CEX/oracle feeds; inflated equity then borrowed) |
| Aggregator feed returning an inverted/wrong price | position PnL settled off a bad index | **Synthetix sKRW** 2019-06: a feed on a very low-volume pair reported an inverted price and a bot traded against it before the feed was disabled; published loss figures differ by source, so cite the mechanism, not the number (fix was price banding, then a new aggregator) |
| Liquidation bonus / self-liquidation extraction | bounded by bonus × position, repeated | no flagship six-figure public case yet; appears in audits as "liquidator chooses closeSize" |
| Funding double-accrual on partial close | slow, ~0.01–0.5% of OI per interval | recurring audit finding class, not a single headline incident |
| Insurance-fund/ADL ordering (fund credited before loss) | insurance fund, then socialised | recurring in 2023–2024 perp DEX post-mortems |

The honest note for this section: perp losses are usually absorbed by the insurance fund, so
they are under-reported relative to their reachability. Absence of a headline incident is
not evidence of safety — check I1 and I4 by hand.

Sources: https://rekt.news/leaderboard/ ; https://www.cftc.gov/PressRoom/PressReleases/8647-23

## Where reviewers waste time

- **vAMM curve math** (`x*y=k` with virtual reserves) and its funding-rate formula in isolation.
  The vAMM is a pricing device; the exploit is the *boundary* between the vAMM price and the
  external index, and who settles first.
- **Re-deriving the liquidation price formula.** Check instead that the *same* formula is used
  by `isLiquidatable`, `liquidate`, and the UI/keeper API. Divergence is the bug.
- **Keeper bot centralisation** ("who calls `liquidate`") — QA unless the keeper can pick the
  price or the size.
- **Perp fee/rebate parameters** — spec mismatch, QA.
- **Oracle latency as a standalone finding** ("Chainlink could be stale for 1h") without
  showing a liquidation that pays out on the stale price in the same block. Staleness alone is
  medium at best; stale price + a settle path that doesn't re-check is critical.
- **Rounding in PnL for 18-decimal assets** — bounded, unless it is loopable across many
  positions in one tx.

## Reportability test

**Critical**: attacker gains value that the vault/insurance fund must cover, in ≤ 2 txs,
using only self-funded margin (no privilege). Quantify `vaultDelta` and `attackerDelta`; they
must sum to zero across the vault's users. Mango qualifies because the borrowed assets came
from *other users' deposits* — the perp was the lever, the lending pool was the exit.

**High**: liquidation-logic flaw that pays a bonus out of a healthy position, or funding
mis-accrual with a computable per-interval leak (give the rate × OI).

**Medium**: keeper can grief a liquidation (delay it) without profit; oracle staleness with a
bounded window and no same-block settle.

**QA**: "trader can lose money by trading badly", "funding can be negative", "max leverage
is high" — these are risk parameters, not vulnerabilities. Say instead: "max leverage 50x
with a mark price sourced from a venue where $200k moves it 10x" — that is a finding.

**Rejected as "user error"** happens when the PoC requires the victim to open a position at an
attacker-set price. Reframe around the *protocol's* invariant (I1: the vault could not pay),
not the victim's trade.

Sources: https://immunefi.com/immunefi-vulnerability-severity-classification-system-v2-3/ ; https://docs.code4rena.com/awarding/judging-criteria/severity-categorization
