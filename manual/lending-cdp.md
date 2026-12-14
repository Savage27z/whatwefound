# Lending / CDP

Covers money-market pools (Compound cToken forks, Aave aToken forks, Euler eToken style),
isolated CDP/trove systems (Liquity-style, Maker-style vaults), and NFT/long-tail-collateral
lenders. The defining property: **solvency is a derived quantity**, computed from
(oracle × balances × index), never stored. Every critical here is arithmetic in which the
derivation is momentarily wrong.

## Threat model

| Actor | Capital | Txs | Goal |
|---|---|---|---|
| Unprivileged attacker | flashloan (fee only) | 1 | Break "collateral ≥ debt" for one account while it is *their own* account, then exit with borrowed assets |
| Empty-market attacker | 1–10 wei | 2–3 | Be the first supplier, inflate `exchangeRate`, capture the next supplier's deposit |
| Liquidator / MEV bot | gas only | 1 | Trigger `liquidate` when the bonus exceeds gas + swap slippage; in the pathological case, *self-liquidate* to extract the bonus from your own position |
| Governance/upgrade actor | quorum | 1 (inside a timelock) | Change `collateralFactor`, interest model, or oracle wiring for an already-open position |
| Cross-market attacker | flashloan | 1 | Use market A's manipulable spot as the price of market B's collateral |

Two distinctions drive most severity calls:
- **Theft from other users** (pool cash leaves) vs **bad debt** (debt remains, cash is gone,
  `totalBorrows` unreduced). Bad debt is only critical when the protocol has no
  reserve/backstop to absorb it — write the number: `badDebt > totalReserves + insurance`.
- **Who loses**: an attacker self-liquidating their *own* position for a bonus is a
  transfer from the pool's reserves to the attacker, i.e. real loss, even though no third
  party's account was touched.

Sources: https://github.com/transmissions11/solcurity ; https://github.com/crytic/building-secure-contracts

## Asset flow map

```
supplier --assets--> market cash (token.balanceOf(market))
                     |                              \
                     | interest accrual              \__ reserves (totalReserves, admin-claimable)
                     v
              exchangeRate / liquidityIndex -> supplier's cToken/aToken balance
                     |
borrower <--assets-- /  debt stored as (principal × borrowIndex) or scaledBalance
    |
    |-- collateral locked in the same or another market
    v
liquidator --repay debt--> seizes collateral at (1 + liquidationBonus)
                           |
                           v
                    surplus (if any) returned to borrower; deficit = bad debt
```

Three places value is *not* where reviewers look:
1. **`token.balanceOf(this)` is the source of truth in Compound forks.** Any transfer into
   the market that does not mint shares (donation) changes `exchangeRate` for everyone.
   This is simultaneously the empty-market attack and the collateral-inflation primitive.
2. **`totalReserves` sits inside the exchange-rate formula but outside `cash`.** An admin
   `_reduceReserves` that does not check `cash >= totalReserves + ...` can make the rate
   retroactively wrong and brick withdrawals.
3. **The liquidation path moves value twice** — debt burn, then collateral seize — and in
   between the account is neither solvent nor liquidatable. Reentrancy in that gap is the
   cheapest critical (Euler 2023).

## The 12 questions that find most criticals here

1. **Can the exchange rate be moved between a deposit and a withdraw in one transaction?**
   Trace `exchangeRate` inputs: `cash` (balanceOf), `totalBorrows`, `totalReserves`,
   `totalSupply`. If any input can be changed by an unprivileged transfer (donation,
   direct repay to the market, `skim`), a 2-tx sequence inflates and deflates it. Formula
   to check by hand: `shares = assets * S / (D + V)` with `S=1` — if `D ≥ V` the victim
   mints **0** shares.
2. **Does `liquidate` check that `violator != liquidator`, or that a third party
   benefits?** If not, the attacker opens a max-LTV position, moves the price one tick, and
   self-liquidates to harvest `liquidationBonus` from their own collateral, leaving the
   shortfall in the pool (Euler: `donateToReserves` produced the shortfall; the
   self-liquidation monetised it).
3. **Is every user-facing entry point preceded by `accrueInterest()`?** A missing accrual
   lets a borrower repay at a stale `borrowIndex` and keep the difference; a missing accrual
   before `liquidate` lets a position be seized that has just become healthy.
4. **Can debt be reduced without a token inflow of the same amount?** Grep every
   `totalBorrows -=` and `borrowBalance -=`. Each must be adjacent to a `safeTransferFrom`
   whose return/`balanceDelta` is verified.
5. **Does `borrow` verify collateral *after* the transfer?** Checks-effects-interactions:
   if `borrow` transfers first and calls `updateInterest`/`checkLiquidity` after, a
   callback-capable collateral token (ERC777/ERC677/ERC1155, or a token with a
   transfer hook) re-enters and doubles the debt while collateral is counted once.
6. **Is the market's cash checked before `_reduceReserves`/admin withdrawal?** Otherwise
   reserves can be pulled out from under open positions, making `exchangeRate` fall below
   the value owed to suppliers.
7. **Is `accountLiquidity` computed with the same oracle snapshot as `getAccountSnapshot`
   used at liquidation?** Two reads of `latestRoundData()` in one tx, with the
   sequencer/round moving between them, is the stale-vs-fresh price bug; on L2 it is the
   missing `updatedAt` / sequencer-uptime check.
8. **Can a position enter liquidation without any price change?** Look for division by
   `collateralFactor` vs multiplication, `LTV` applied to the wrong side, or
   `borrowLimit` denominated in one asset and compared against another asset's value.
9. **Does the seize path re-check the borrower's health after seizing?** A seize that takes
   *all* collateral while debt remains converts a partial liquidation into instant bad
   debt. `closeFactor` must cap `repayAmount`, and `seizeTokens` must be clamped to the
   position's actual collateral.
10. **Are the collateral and borrow decimals the same universe?** `1e18` vs `1e6` mixing
    (USDC collateral, wBTC debt) is where `logic.precision-rounding` becomes a real
    borrow-limit bypass; check every `* 1e18 / price` against the feed's own decimals.
11. **Does a market with 0 supply / 0 borrows short-circuit the rate?** Compound-style
    `getCashPrior()`-based initialization sets `exchangeRate = initialExchangeRateMantissa`
    only when `totalSupply == 0`; if the fork removed that branch, the first supplier
    determines the price of everyone else's shares.
12. **Is `repay`/`withdraw` callable during a `flashLoan` callback on the same market?**
    Aave-style `flashLoan` + `repay` in the callback lets you close a liquidation-eligible
    position for free if the accounting uses `balanceOf` deltas that include the borrowed
    amount.

Sources: https://secureum.substack.com/ (Epoch 0/1 checklists) ; https://swcregistry.io/

## Invariant catalogue

```solidity
// I1 — debt is backed by accounting, not by hope
assert(totalBorrows == sum(borrowBalance[user]) + roundingError);       // roundingError <= nUsers wei

// I2 — exchange rate only rises from interest, never from transfers
uint256 er0 = exchangeRate();
token.safeTransfer(address(market), 1 ether);                            // donation
assert(exchangeRate() == er0);                                           // FAILS on every Compound fork

// I3 — no user can extract more value than they deposited + legitimate yield
for all u: valueWithdrawable(u) <= valueDeposited(u) + accruedInterest(u) - fees(u);

// I4 — every account is either solvent or liquidatable, never both, never neither
for all u: health(u) >= 0 || isLiquidatable(u) == true;

// I5 — liquidation never increases the protocol's shortfall beyond the discount paid
badDebt_after <= badDebt_before;                                         // Euler 2023 broke this

// I6 — cash covers reserves and cannot be double-counted
assert(cash >= totalReserves);                                           // must be checked BEFORE _reduceReserves

// I7 — a single tx cannot move the price input used for health by > tolerance
oraclePrice(t) == oraclePrice(t) within a block when health is computed twice;
```

Non-obvious: I2 is the invariant that separates "we use `balanceOf` because it's gas-cheap"
from "we are exploitable". Any protocol whose `exchangeRate` reads `balanceOf` fails it by
construction — so the finding must be *reachability of a donation before a victim deposit*,
not the formula itself. Write the finding as I2 + the 2-tx sequence + the loss formula
`loss = V * (1 - S/(S+ΔS))`.

## Known-loss table

| Bug class | Typical loss | Examples (name / date / reported magnitude) |
|---|---|---|
| Liquidation/self-liquidation with unchecked donation | protocol reserves + open positions, i.e. up to TVL | **Euler Finance** 2023-03, ~$197M (`donateToReserves` skipped health check, then self-liquidate) |
| Empty-market / exchange-rate inflation | one market's TVL, often $1M–$20M | **Hundred Finance** 2023-03, ~$7M; **Sonne Finance** 2024-05, ~$20M |
| Reentrancy via callback-capable collateral | full pool liquidity | **Cream Finance** 2021-10, ~$130M (AMP token hook during borrow); **Rari/Fuse** 2022-05, ~$80M |
| Spot-price collateral valuation | borrow limit, capped by pool depth | **Inverse Finance** 2022-04, ~$15.6M; **Mango Markets** 2022-10, ~$114M |
| Oracle feed manipulation on a thin reporter set | minted synthetic debt | **BonqDAO** 2023-02, ~$120M nominal (Tellor) |
| Bad-debt/collateral-factor misconfiguration | slow bleed, not a single tx | **Venus/BNB** style events, recurring; usually classified medium unless a backstop is drained |

Magnitudes are as reported in public post-mortems; treat as order-of-magnitude, not audit
inputs. The *class* column is what transfers to unseen code.

Sources: https://rekt.news/leaderboard/ ; https://github.com/SunWeb3Sec/DeFiHackLabs

## Where reviewers waste time

- **Standard OZ ERC20/ERC721 conformance** in a market that only handles 3 whitelisted
  assets — the token set is fixed and known; spend that hour on `balanceOf` accounting instead.
- **`nonReentrant` coverage as a checklist item.** Its presence is not safety; on forks the
  modifier is often on `borrow` but not on `liquidate`, and the exploitable gap is the
  unguarded one. Check *which* functions share the guard, not that it exists.
- **Gas/packing and `uint128` casts** unless the cast is on user-supplied amounts
  (`uint128(amount)` in a withdraw path is a real truncation finding; in a config path it
  is not).
- **"Admin is an EOA" / "no timelock"** — a centralisation note. Only escalate when you can
  name a call that moves user funds *without* a delay that users can react to
  (e.g. `setCollateralFactor` on an open market with no pause).
- **Interest-model math** (kinks, `baseRate + slope*U`) — almost never the exploited part;
  the exploited part is the *index update ordering* around it.
- **Re-deriving the Compound exchange-rate formula from scratch** in a fork. Instead diff
  the fork's `exchangeRateStoredInternal` against upstream and look for the removed
  `if (totalSupply == 0)` branch or the changed `getCashPrior()`.

## Reportability test

Valid **critical** needs all four:
1. **Reachability without privilege.** The attacker is an ordinary `msg.sender`; no
   `onlyOwner`, no governance vote you cannot win with borrowed capital.
2. **Quantified value movement.** A number: "attacker nets X of pool cash, bad debt Y,
   `Y > totalReserves + backstop`". State the block conditions.
3. **The loss falls on someone other than the attacker** — suppliers, the reserve, or a
   liquidator who was front-run. Self-inflicted loss in the attacker's own position is only
   critical if the shortfall is socialised (bad debt), which is exactly the Euler shape.
4. **Not the documented design.** "Liquidators may self-liquidate" stated in docs is a QA
   note; "`donateToReserves` is intended for the treasury" is not a defence when it also
   clears a solvency check.

Downgrade to **QA/low** when: the only broken path requires the admin to set a value outside
a documented range; the impact is a temporary DoS on one asset with an alternate market;
rounding is bounded by wei per call and cannot be looped; or the "attack" requires the
victim to sign a transaction with `minOut = 0` they were never prompted to sign.

**Rejected as "known issue"** usually means the sponsor already documented the behaviour —
counter it with a *delta*: same mechanism, but a path the docs did not cover, or a magnitude
outside the documented bound ("donation inflates the rate" is known; "donation makes the
next depositor mint 0 shares and lose 100% of a `V`-sized deposit" is the finding).

Sources: https://immunefi.com/immunefi-vulnerability-severity-classification-system-v2-3/ ; https://docs.code4rena.com/awarding/judging-criteria/severity-categorization
