# logic.accounting-error

**When to look for this:** two variables are supposed to describe the same pot of value (`totalStaked` vs `balanceOf(this)`, `totalBorrows` vs `sum(debt)`, `reserves` vs the fee token held), or an internal bookkeeping step is skipped on one branch (`accrueInterest` on `transfer`, `updateReward` on `withdraw`).

## Shape of the bug

The contract's own numbers drift away from the assets it actually holds or owes. Concrete shapes: (a) `totalReserves`/`totalBorrows` updated in `borrow` but not in `repay`/`liquidate` (or vice versa), so `cash` is computed from a number that no longer reflects reality; (b) an interest/fee accrual that is applied on some entrypoints and skipped on others, so a caller can move value at an un-accrued rate; (c) `rewards` credited in one asset unit and paid in another without a unit conversion; (d) a "fees" bucket that is credited and later swept, double counting the same tokens; (e) `accrueInterest` computing interest from `block.timestamp` but using the *last* accrual time of a different market; (f) an `uint128`/`uint64` narrowing that silently truncates a balance (see `logic.precision-rounding`).

## Where it lives

- Lending (`Compound`/`Aave` forks): `totalBorrows`, `totalReserves`, `borrowIndex`, `liquidityIndex`, `accrueInterest`, `_reduceReserves`
- Vaults: `totalAssets`, `totalDebt`, `totalIdle`, `harvest`, `report`
- Staking: `totalStaked`, `rewardPerTokenStored`, `lastUpdateTime` per-asset vs per-pool
- AMM/CLMM: `protocolFees`, `feeGrowthGlobal`, `totalSupply` of LP
- Bridges: `locked`/`minted` per chain, per-token accounting in a registry
- Any `sync()`/`skim()` that re-syncs reserves from balances after the accounting was already debited

## Smell list

1. `totalBorrows`/`totalDebt` written in `borrow` but the corresponding `-=` missing on the `repay`/`liquidate` path (or the reverse), so `cash = balanceOf(this)` and `totalBorrows` diverge over time.
2. `accrueInterest`-style function exists but is not called at the top of every state-changing entrypoint — enumerate them; one missing call is the bug.
3. Two entrypoints that move the same underlying update different aggregates (`totalAssets` vs `totalStaked`), so `totalAssets > balanceOf(this)` on one path.
4. A fee/reserve variable is increased and the same tokens can be swept, or swept twice (`_reduceReserves` without decrementing, `withdrawFees` without `fees = 0`).
5. `block.timestamp` deltas computed against a storage field that another function also writes (shared `lastUpdate` between markets/pools).
6. Reward accounting updated *after* the balance mutation inside the same function (claim-then-update ordering).
7. `uint128`/`uint64`/`int256` casts on balances or share amounts with no overflow guard (`SafeCast` absent).
8. `skim`/`sync` present: it re-derives reserves from `balanceOf`, which converts any accounting drift into a free withdrawal or a DoS.

## Grep / search strings

```bash
rg -n --glob '*.sol' 'totalBorrows|totalDebt|totalReserves|totalAssets|totalIdle|totalStaked'
rg -n --glob '*.sol' 'accrueInterest|_accrue|updateInterest|_updateIndex'
rg -n --glob '*.sol' 'function (repay|repayBorrow|liquidateBorrow|redeem|withdraw)' -A 6
rg -n --glob '*.sol' 'safe128|uint128\(|uint64\(|int256\('
rg -n --glob '*.sol' 'function (sync|skim)\('
rg -n --glob '*.sol' 'withdrawFees|_reduceReserves|collectFees|protocolFees'
```

## Invariants to break

1. `assert(totalBorrows == sum(accountDebt))` after any sequence of borrow/repay/liquidate (allow ≤1 wei of rounding).
2. `assert(cash + totalBorrows - totalReserves == balanceOf(underlying))` (Compound's `getCashPrior` identity) after every entrypoint.
3. `assert(totalAssets >= sum(userClaim))` — the vault can always pay every claim; a break means one user's withdrawal is paid from another's principal.
4. `assert(rewardsOwed <= rewardTokenBalanceOf(pool))` after every claim: the pool must not promise more than it holds.
5. `assert(totalSupplyOfShares * exchangeRate == totalAssets)` within rounding after each entrypoint.

## Attack recipe

1. Find the identity the protocol intends (`cash + borrows - reserves == balance`) and evaluate it on-chain at the current block via `cast call` on the relevant getters. A discrepancy is the finding; identify which entrypoint creates it.
2. Choose the exploit direction: if `totalBorrows` under-counts, `repay` less than you borrowed and let the *reported* debt hit zero while you keep the difference; if `totalAssets` over-counts, withdraw more than your fair share.
3. Loop the leak in one transaction when the leak is per-call (usually a few wei per iteration, so a `for` loop over 1000 unbacked redemptions or deposit-then-withdraw round trips).
4. If the drift is only exploitable at a boundary (e.g. `cash < totalBorrows`), first push the state to the boundary with a flash loan, then exercise the skewed branch.
5. Cash out the leaked asset before any `accrueInterest`/`sync` call corrects the aggregate.

## False positives

- The aggregate is intentionally a lagging estimate (`totalBorrows` after `accrueInterest`) and the consumer always calls `accrueInterest` first.
- The mismatch is bounded by dust and the protocol's `require(assets >= minOut)` prevents extraction.
- `reserves` is deliberately not backed by tokens (accounted as protocol revenue claim) — check the docs and the withdrawal path.
- Difference caused by rebasing tokens or fee-on-transfer tokens that the protocol documents as unsupported.

## Confirmed examples

1. **Saddle Finance, 2021-01-19** (Ethereum, ~$8M). The `MetaSwap`/`Swap` pool math mishandled a token's decimals/rates, letting the attacker drain the pool with repeated swaps — the accounting between the virtual price and the underlying balances diverged from the actual holdings. https://rekt.news/saddle-finance-rekt
2. **Yearn Finance yDAI/yUSDC/yUSDT/yTUSD, 2021-02-04** (Ethereum, ~$11M). The attacker exploited a bug in the legacy v1 vault's `earn`/`withdraw` accounting together with a flash loan, draining the vault's assets against the shares it had issued. https://rekt.news/yearn-rekt
3. **Value DeFi, 2020-11-14** (Ethereum/BSC, ~$7M). The multiStables pool allowed a flash-loan-funded swap whose fee/balance accounting was inconsistent with the `balances[]` array, letting the attacker withdraw more than the deposited value. https://rekt.news/value-defi-rekt
