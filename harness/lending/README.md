# lending — money-market invariant harness

A one-collateral / one-debt money market with an LTV check, a liquidation bonus, a
per-user interest accrual and declared bad debt, plus a handler that fuzzes
deposit / withdraw / borrow / repay / liquidate / price-move / time-warp.

```
lending/
├── foundry.toml            # 256 runs × 64 depth, fail_on_revert = false
├── src/
│   ├── MockERC20.sol
│   ├── MockOracle.sol      # settable price, only the pool may move it
│   ├── Math.sol            # mulDiv / mulDivUp
│   └── MockLendingPool.sol # the system under test
└── test/
    ├── handler/LendingHandler.sol   # bindings + ghost variables
    ├── LendingInvariants.t.sol      # the invariants
    └── LendingUnit.t.sol            # stateless fuzz on the exact boundaries
```

```bash
forge install foundry-rs/forge-std   # already vendored in lib/
forge build && forge test -vv
```

## The accounting model

| State | Meaning |
| --- | --- |
| `userCollateral[a]`, `totalCollateral` | collateral token units; `totalCollateral == Σ userCollateral` |
| `userDebt[a]`, `totalBorrows` | debt units; `totalBorrows == Σ userDebt` **exactly** |
| `liquidity` | debt asset the pool believes it holds |
| `badDebt` | debt written off when a liquidation ran out of collateral |

Interest is accrued **per user on touch** (`_accrue`, 1e10/1e18 per second ≈ 31.5 %/yr).
That is why `totalBorrows == Σ userDebt` is exact rather than "within dust per user":
there is no global borrow index whose rounding has to be absorbed. See
*what this does not catch* before you port the invariant to an index-based codebase.

## Invariants

| Invariant | What it means | Why an auditor cares |
| --- | --- | --- |
| `invariant_protocolSolvency` | `Σ debtValue ≤ Σ collateralValue × liquidationThreshold` over every actor | Nothing is off the books: debt is never larger than the collateral that backs it, net of what the keeper already liquidated |
| `invariant_cannotWithdrawOrBorrowBeyondAllowance` | ghost counters `overAllowanceWithdraws` and `overLimitBorrows` stay 0, and `blockedWithdraws > 0` | "No account can withdraw more than its healthy allowance". The handler *attacks* the boundary (`withdrawBeyondAllowance`, `borrowBeyondLimit`) instead of trusting `maxWithdraw`, so the counter only stays 0 if the pool really enforces the limit |
| `invariant_totalBorrowsEqualsSumOfUserDebt` | `totalBorrows == Σ userDebt`, and the handler's independent `ghostSumDebt` agrees with both | The protocol's own debt accumulator must match the sum of the per-user rows; drift here is how over-borrowing hides |
| `invariant_poolHoldsAtLeastItsAccounting` | `collateral.balanceOf(pool) ≥ totalCollateral`, `debt.balanceOf(pool) ≥ liquidity`, and `totalCollateral == Σ userCollateral` | The protocol never holds less of an asset than it claims. Catches any path that moves tokens out without touching accounting |
| `invariant_badDebtAccounting` | handler ghost of written-off debt equals `pool.badDebt()` | Losses must be *declared*. A pool that hides a write-off instead of booking it cannot be reconciled |
| `invariant_handlerExercisedEveryPath` | every binding succeeded at least once | A handler that reverts on every call makes every other invariant vacuously true |

Auxiliary ghosts: `ghostSumDebt`, `ghostSumCollateral`, `ghostBadDebtSeen`, plus per-path
counters (`depositCalls`, `borrowCalls`, `liquidationCalls`, `priceMoves`, `warps`).

### The keeper in the handler

`movePrice` and `warp` liquidate everything liquidatable before they return. Without
that, a 50 % price crash legitimately breaks `invariant_protocolSolvency` and the
harness would report a false positive. This is deliberate: **the invariant is about
protocol accounting, not about price risk**. If you want price risk in scope, drop the
keeper loop and change the invariant to `Σ debtValue ≤ Σ collateralValue × liqThreshold + declaredShortfall`.

## What this does NOT catch

- **Interest-index rounding.** A Compound/Aave-style global borrow index makes
  `totalBorrows == Σ userDebt` false by dust: restate it as
  `Σ userDebt ≤ totalBorrows ≤ Σ userDebt + 1 wei per user`.
- **The rate model.** One linear rate, no utilisation curve, no reserve factor, no
  jump-rate kink, no `borrowIndex` overflow after decades.
- **Oracle risk.** One settable price, no staleness, no deviation threshold, no
  sequencer check, no decimal handling, no spot-pool manipulation. Manipulating an
  oracle is a different engagement.
- **Per-account health after a price move.** Only checked at action time (unit tests)
  and by the keeper. Accounts can legally sit between the collateral factor (0.80)
  and the liquidation threshold (0.85) — the aggregate invariant is a *net* one, so a
  whale can mask a small insolvent account. Set `liquidationThreshold == collateralThreshold`
  if you want the strict per-account form.
- **Liquidation mechanics.** No close factor, no partial-liquidation cap, no auction,
  no bad-debt socialisation, no isolation/e-mode, no caps or borrow limits beyond cash.
- **Cross-asset value.** Debt is treated as 1:1 with the value unit; multi-asset
  decimals and per-asset prices need a price registry.
- **MEV, gas, reentrancy, access control, flash-loan collateral.**

## Pointing it at a real protocol

1. **Target.** Deploy or fork the real pool (`vm.createSelectFork`), then deploy
   `LendingHandler` against it. Only the handler is fuzzed: `targetContract(address(handler))`.
2. **Bindings.** Keep one binding per entrypoint you care about: `supply`, `withdraw`,
   `borrow`, `repay`, `liquidate`. The two things that make adopters' handlers useless
   are (a) blind `bound()`s that revert, and (b) never reaching liquidation. Fix both by
   querying the protocol: `userCollateral`/`maxWithdraw`/`maxBorrow` here, or
   `getUserAccountData` on Aave, `getAccountLiquidity` on Compound. In the Aave/Compound
   case pass the *computed* limit as the upper bound and let the fuzzer choose below it.
3. **Price.** Replace `MockOracle` with the real feed, and give the handler a `movePrice`
   that calls the oracle's own admin function under `vm.prank(oracleAdmin)` (or
   `vm.mockCall` the feed if the real one is immutable). Keep the keeper loop.
4. **Ghost variables to add.**
   - `ghostSumDebt` / `ghostSumCollateral` — snapshot *before* and sync *after* every
     call, including liquidation of a *different* account; the accrual inside
     `liquidate` silently changes the borrower's debt.
   - `ghostBadDebtSeen` — the delta of the protocol's bad-debt counter per call.
   - `overAllowanceWithdraws` / `overLimitBorrows` — incremented only when an
     over-limit action *succeeds*. This is the whole point of the boundary probes.
   - value-normalised per-actor in/out (`sumDepositedValue`, `sumWithdrawnValue`) if you
     want to bound extraction in price terms.
5. **Budget.** ~1–2 hours: 30 min to bind supply/withdraw/borrow/repay, 30 min to make
   liquidation reachable (fund a liquidator, crash the price, assert the counter moves),
   30 min on ghosts.

## Recorded demonstration: the harness has teeth

Deliberate bug — delete the health check in `withdrawCollateral`:

```solidity
_accrue(msg.sender);
- if (amount > maxWithdraw(msg.sender)) revert Unhealthy();
userCollateral[msg.sender] -= amount;
```

`forge test --mc LendingInvariantsTest` — **FAILS** (2 of 6 invariants, 3-call shrink):

```
[FAIL: withdrew past maxWithdraw: 1 != 0] invariant_cannotWithdrawOrBorrowBeyondAllowance
[FAIL: sum(debt) exceeds sum(collateral * liquidation threshold): 5337 > 5100] invariant_protocolSolvency
	[Sequence] (original: 62, shrunk: 3)
		calldata=depositCollateral(uint256,uint256) args=[0, 4]
		calldata=borrow(uint256,uint256) args=[0, 6.205e75]
		calldata=withdrawCollateral(uint256,uint256) args=[5687036670904, 1.157e77]

LendingInvariantsTest invariants: 2/6 invariants broken
```

After reverting the change — **PASSES** again:

```
[PASS] invariant_badDebtAccounting
[PASS] invariant_cannotWithdrawOrBorrowBeyondAllowance
[PASS] invariant_handlerExercisedEveryPath
[PASS] invariant_poolHoldsAtLeastItsAccounting
[PASS] invariant_protocolSolvency
[PASS] invariant_totalBorrowsEqualsSumOfUserDebt
 LendingInvariantsTest invariants (runs: 256, calls: 16384, reverts: 0)
Suite result: ok. 1 passed; 0 failed; 0 skipped
```
