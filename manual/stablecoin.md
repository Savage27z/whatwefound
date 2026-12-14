# Stablecoin (fiat-backed, CDP, algorithmic)

Covers mint/redeem systems (USDC-style issuer contracts, PSM), crypto-collateralised
stablecoins (DAI/LUSD/MIM shape), and partially/algorithmically collateralised designs
(UST/Iron shape). The defining property: **the token's price depends on a promise that the
mint and redeem paths keep it redeemable**; the exploit either mints without collateral or
buys the promise back cheaper than it sold it.

## Threat model

| Actor | Capital | Txs | Goal |
|---|---|---|---|
| Mint-bypass attacker | gas only | 1 | Obtain stables without posting collateral (rounding to zero, unbacked mint path, oracle priced at 0) |
| Peg-attacker | short + spot inventory | many | Force a depeg, then buy the stable below peg and redeem at par (self-profiting bank run) |
| Redemption-queue gamer | stables | 1 | Front-run a known adverse event (slashing, collateral default) by redeeming at the still-stale price |
| Recursive-borrower | flashloan | 1–3 | Deposit the stablecoin as collateral for itself (or a basket containing itself) and borrow more of it |
| Governance attacker | flashloan for votes | 1 | Lower the collateral ratio or whitelist a fake oracle, then mint |
| PSM/LP imbalancer | stables | 1 | Drain the peg buffer and leave the protocol holding the depreciating leg |

Two different findings are constantly confused: **"the design can depeg"** (fix: it is a
stablecoin) and **"an unprivileged party can mint unbacked units or redeem above the
collateral ratio"** (fix: a patch). Only the second is a critical.

Sources: https://github.com/transmissions11/solcurity ; https://secureum.substack.com/

## Asset flow map

```
collateral (ETH/USDC/LP) --deposit--> CDP vault / PSM
                                        |
                                        |-- debt ceiling, stability fee (rate accumulator)
                                        v
                              stablecoin minted (totalSupply)
                                        |
                         redeem --> collateral returned, fee to surplus buffer
                                        |
                        backstop / surplus buffer absorbs collateral shortfall
```

Three thin points:
1. **`totalSupply` vs `totalCollateralValue`.** Every stablecoin is a two-sided invariant
   system; if any path changes one side without the other, the excess is free money. Grep for
   `mint(` and check the adjacent collateral/accounting update, then for `burn(` and check the
   reverse (a `burn` without releasing collateral traps funds; a `burn` that releases without
   burning is a drain).
2. **The peg buffer (PSM) is a second, weaker vault.** `swap(stable, USDC, 1:1)` is a mint in
   disguise; if the PSM has no capacity check or fee, it can be drained to zero and the
   surplus buffer absorbs the loss.
3. **The stablecoin priced by its own venue.** Collateral valuation that reads the stable's
   own DEX pool means a depeg lowers your borrowing power *and* your collateral at once —
   a reflexive loop an attacker can push with one swap.

## The 12 questions that find most criticals here

1. **Can `mint` succeed with zero collateral delta?** Walk every `_mint` caller. Rounding:
   `collateralValue * ratio / price` truncating to 0 is fine; `1e18` mismatches that *round up*
   are a free mint. Check `debtAmount = collateral * price / 1e18` for upward rounding.
2. **Is `redeem` priced at the last oracle round rather than a fresh one?** A 1-tx
   `redeem(par)` after the collateral has already dropped (and before the oracle updates) is
   the classic run-for-the-exit. On L2, the missing `updatedAt`/sequencer check makes this
   free.
3. **Can the stablecoin be used as collateral for itself, directly or through a basket?**
   Recursion means each unit of stable backs 1/ratio units of debt; at `ratio < 1` a
   self-collateralised loop mints unbounded stables. Check every accepted collateral token
   for stable-derivative ancestry (LP of stable pairs, vault shares of a stable strategy).
4. **Does the PSM check capacity and fee on both directions?** `swapIn` that mints 1:1 with a
   fee taken *after* the mint, or that lacks `capacityLimit`, is a free peg subsidy.
5. **Is the stability fee accrued with a monotonic index that survives `rate == 0` intervals?**
   `debt = principal * rateAccumulator` — if the accumulator resets on parameter change, all
   accrued fees vanish (loss to the surplus buffer, usually medium) or double (real loss).
6. **Can a position be opened and closed at the same price in one tx to harvest a
   redemption fee/rebate?** Check for `require(block.number > openBlock)` style protections on
   any fee that changes direction.
7. **Is the collateral ratio computed from the *manipulable* price of an LP token rather than
   the LP's underlying?** `LP_price = 2*sqrt(k)` vs `2*reserve/totalSupply` — the latter is
   donation-inflatable; the former is manipulation-resistant but stale under fees.
8. **Who can `burn` / `forceRedeem`?** A permissionless `burn(from, amount)` (e.g. an
   ERC20Burnable inherited into the stablecoin) lets anyone destroy another user's balance —
   or, worse, a `burn` path that releases collateral to `msg.sender` rather than the owner.
9. **Does the system treat `totalSupply` as a liability and `balanceOf(this)` as an asset?**
   If the stablecoin contract's own balance is counted in reserves, anyone can inflate
   reserves by transferring stables to it (a self-referential reserve).
10. **Is the depeg-prevention mechanism (PSM, redemption, buyback) funded by a buffer that
    itself holds the stablecoin?** Then the buffer evaporates at exactly the wrong moment and
    is a design finding, not a code bug — say so explicitly in the report.
11. **Can a single block move the collateral price used for liquidation and for the peg
    oracle at once** (same pool)? Then liquidations + redemptions all fire at the manipulated
    price; the attacker is on the profitable side of both.
12. **Is the "algorithmic" leg minted against a claim on the protocol's own future, with no
    cap?** Unbounded seigniorage against a TWAP is Iron/UST shape; the finding is the missing
    cap or the TWAP window, not the concept.

Sources: https://swcregistry.io/ ; https://secureum.substack.com/

## Invariant catalogue

```solidity
// I1 — every unit in circulation is backed at the protocol's own ratio
assert(totalSupply * pegTarget <= totalCollateralValue(conservativePrice) * collateralRatio);

// I2 — mint is a swap, not a gift
for all mint txs: deltaCollateralValue >= deltaStableMinted * ratio;   // tolerance: 0 (round down only)

// I3 — redeem never pays more than the pro-rata claim
for all redeem txs: collateralOut <= stableBurned * collateralValue / totalSupply;

// I4 — PSM is balance-preserving
assert(totalAssetsAfter(PSM) + fee == totalAssetsBefore(PSM));

// I5 — the stablecoin is not its own backing
assert(!isCollateral(stableAddress) && !isCollateral(lpContaining(stableAddress)));

// I6 — fees accrue monotonically
assert(rateAccumulator(t) >= rateAccumulator(t-1));

// I7 — no path reduces collateral without burning at least as much debt (and vice versa)
assert(collateralDeltaSign == -debtDeltaSign || (collateralDelta == 0 && debtDelta == 0));
```

I2 is the one to instrument: a fuzzer that calls `mint` with arbitrary collateral token,
amount, and price decimals finds most of this class in an hour.

## Known-loss table

| Bug class | Typical loss | Examples |
|---|---|---|
| Algorithmic/partially-collateralised reflexivity (bank run) | entire market cap, $B | **Terra UST** 2022-05 (curve pool imbalance → mint/burn loop); **Iron Finance** 2021-06 (~$2B market cap wiped) |
| Governance capture of the mint | protocol treasury, $100M+ | **Beanstalk** 2022-04, ~$182M (flashloan-funded vote on a stablecoin protocol) |
| Oracle-priced CDP with thin reporter set | minted debt | **BonqDAO** 2023-02, ~$120M nominal (BEUR minted against a manipulated Tellor WALBT price) |
| Exchange-rate/accounting bug in the stable AMM leg | pool TVL | **Platypus Finance** 2023-02, ~$8.5M (USP collateral accounting) |
| Compromised deployer mint key | unbounded mint | **Ankr aBNBc** 2022-12, ~$15M (infinite mint, dumped through a lending market) |

Sources: https://rekt.news/leaderboard/ ; https://github.com/SunWeb3Sec/DeFiHackLabs

## Where reviewers waste time

- **"This stablecoin can depeg"** as a finding. Every stablecoin can. The reportable version
  names a mechanism that *pays the attacker* for causing the depeg.
- **Redemption/stability fee parameter tuning** — QA; the parameter is governance's.
- **Collateral onboarding centralisation** ("admin can add a bad collateral") — QA unless the
  addition is instant and unbounded on an open vault (then it is "admin can steal", still
  usually out of scope, but say it as a trust assumption in one line).
- **Rounding in `convertToAssets` for 6-decimal stables** — bounded to 1 wei per call unless
  the result is used as a mint amount (then it is the whole finding).
- **ERC20 conformance of the stablecoin** (permit, blacklist) — the interesting part of a
  blacklist is whether `transfer` reverts for the *pool*, not whether it exists.
- **Re-deriving the interest/fee model** — the exploited part is the accumulation ordering.

## Reportability test

**Critical**: an unprivileged address ends with stables (or collateral) it did not pay for,
or redeems at par while the collateral is already below par — and the shortfall lands on
holders/surplus. Give the numbers: units minted, collateral moved, ratio before/after.

**High**: a bounded but repeatable leak (e.g. PSM fee bypass costing the buffer per swap) or
a redemption path that can be front-run once per oracle update.

**Medium**: peg-mechanism weakness that requires an external shock; fee mis-accrual with a
computable but small drift.

**QA**: "no circuit breaker on depeg", "oracle can be stale", "guardian can pause" — all
design/trust statements. Convert each into a *question* instead: "if the guardian pauses
`redeem`, can holders still exit via the PSM?" — a pause that traps users during a run **is**
a finding, because it converts a price event into a total loss.

**Rejected as "known issue"**: sponsors often pre-document "PSM can be drained in a depeg".
Counter with the non-depeg case: drain the PSM with *no* price event, using a fee/capacity
bypass. That is a different bug with the same function name.

Sources: https://immunefi.com/immunefi-vulnerability-severity-classification-system-v2-3/ ; https://docs.code4rena.com/awarding/judging-criteria/severity-categorization
