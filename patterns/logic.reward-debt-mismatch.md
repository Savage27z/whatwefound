# logic.reward-debt-mismatch

**When to look for this:** a MasterChef-style staking contract, a fee-distribution vault, or a "claim" function that pays out from a shared accumulator — and you are asked whether `accrued(user)` can exceed what the user's stake actually earned, or whether two accounting paths can both pay the same reward.

## Shape of the bug

Rewards are tracked as `accrued = balance * (accRewardPerShare - userDebt)` (or `rewardDebt = stake * accRewardPerShare` set at stake time). The invariant is `sum(userAccrued) + undistributed <= rewardBudget`. It breaks in five ways: (a) `_updatePool()`/`updateReward()` is not called in the modifier on one entrypoint, so a user moves stake and resets `userDebt` while `accRewardPerShare` is stale (a free claim of the whole pending delta); (b) `rewardDebt` is set from the *pre-transfer* stake amount while the stake is added after (or vice versa), leaving a negative debt that pays out on the next claim; (c) `totalStaked` used in `rewardPerToken` is the LP's `balanceOf(this)` and is donated to, inflating the per-share accumulator for a single block; (d) rewards paid in a token the contract does not hold, or two distributors crediting the same `accrued` field; (e) the "sweep/emergencyWithdraw" path pays rewards without zeroing `userDebt`, so the user can claim twice.

## Where it lives

- MasterChef forks and their rewarders (`stake`, `withdraw`, `harvest`, `emergencyWithdraw`, `pendingReward`)
- veToken / gauge systems (`_updateReward`, `rewardPerTokenStored`, `lastUpdateTime`, `periodFinish`)
- Lending "safety module"/incentives controllers (`claim`, `claimAll`, per-market index)
- Vault fee distribution (`collectFees`, `feeGrowthGlobal`, `distribute`)
- Bridges/aggregators with referral or rebate ledgers (Level Finance shape)
- Any `getReward()` reachable with `amount == 0`

## Smell list

1. A `modifier updateReward(address account)` that writes `rewards[account]`/`userRewardPerTokenPaid[account]` but is missing from one of `stake/withdraw/claim/emergencyWithdraw`.
2. `rewardDebt[msg.sender] = amount * accPerShare / 1e18` computed before `amount` is added to (or removed from) the position, with the position change not re-reflected.
3. `totalSupply` in the reward denominator taken from `stakingToken.balanceOf(address(this))` rather than a `totalStaked` variable.
4. `emergencyWithdraw`/`emergencyExit` that transfers the stake *and* leaves `accrued` claimable.
5. Two functions crediting the same `accrued`/`rewards` mapping (e.g. `harvest` and `collectFees`) with different denominators.
6. `rewardRate` reset without `_updateReward(0)` first, retroactively repricing the period that already elapsed.
7. A referral/rebate ledger crediting by `code`/`userId` without checking the code belongs to a distinct verified referrer (Level Finance shape), allowing repeated self-referral claims.
8. `pendingReward()` view and `claim()` computing the reward with different formulas (view drift), so the payout differs from what the UI promised.

## Grep / search strings

```bash
rg -n --glob '*.sol' 'rewardPerTokenStored|userRewardPerTokenPaid|rewardDebt|accRewardPerShare|accrued'
rg -n --glob '*.sol' 'modifier\s+updateReward|function _updatePool|function _updateReward'
rg -n --glob '*.sol' 'function (stake|deposit|withdraw|harvest|claim|getReward|emergencyWithdraw|exit)\('
rg -n --glob '*.sol' 'balanceOf\(address\(this\)\)' | rg -i 'stak|lp|pool'
rg -n --glob '*.sol' 'referral|referrer|rebate|code\b'
```

## Invariants to break

1. `assert(sum(userAccrued) + rewardBalanceUndistributed <= rewardBudget)` after any sequence — the pool cannot promise more than allocated.
2. `assert(accrued(user) <= stakeAmount(user) * maxApy * dt)` — no user accrues more than the emission schedule allows (catches stale-index double claims).
3. `assert(rewardDebt(user) <= stake(user) * accPerShare / 1e18 + 1)` after every stake/withdraw — debt must reflect the position that exists.
4. `assert(claimedTotal(user) + pending(user) == earnedSinceStake(user))` — no path pays twice (run after `emergencyWithdraw`).
5. `assert(totalStaked == stakingToken.balanceOf(stakingContract))` — excludes donated tokens from the denominator.

## Attack recipe

1. Identify the accrual accumulator and confirm which entrypoints call `_updatePool`. Any entrypoint that moves stake without updating the accumulator is the seam.
2. Stake a minimal amount (1 wei) before the accumulator is updated; then call the entrypoint that mutates stake without updating rewards so `userRewardPerTokenPaid` is refreshed while `accRewardPerShare` is stale — the next `claim` pays the full delta for the whole pool.
3. Alternatively: donate to `stakingToken.balanceOf(this)` if it is the denominator (flash loan) to spike `rewardPerToken`, claim in the same transaction, then withdraw the donation.
4. Repeat in a loop within one transaction, or with N fresh addresses that each stake 1 wei and claim the pool-wide delta.
5. In the referral variant, register a referral code pointing at yourself and claim rebates repeatedly for the same trade ids.

## False positives

- `updateReward` is applied through `_updateReward(msg.sender)` as the first statement inside the body rather than as a modifier.
- The denominator is `totalSupply` of the staking token's *shares* (an accounting variable) rather than `balanceOf`.
- Rewards are funded per-period and `periodFinish` clamps the accrual, so a stale-index claim is bounded to the already-funded budget.
- `emergencyWithdraw` deliberately forfeits rewards (asserts `rewards[msg.sender] = 0`).

## Confirmed examples

1. **Popsicle Finance, 2021-08-04** (Ethereum, ~$20M). The `SorbettoFragola`/`SorbettoFragata` fee-accounting (`feeGrowthGlobal`, `collect`) was exploitable: an attacker contract repeatedly entered the collect path with crafted amounts and withdrew the accumulated fees of other LPs across the pools. Root cause is the mismatch between the per-share fee accumulator and what `collect` actually paid out. https://rekt.news/popsicle-rekt
2. **Level Finance, 2023-05-01** (BSC, $1.1M). The referral-rebate ledger credited rewards through a path that did not validate the claim against a unique, verified referrer relationship, so an attacker claimed the accumulated referral rebates repeatedly. https://rekt.news/level-finance-rekt
3. **Penpie, 2024-09-03** (Ethereum/Arbitrum, $27M). The attacker registered a malicious "market" and used `batchHarvestMarketRewards` to re-enter the harvest while reward balances were being read from the staking contract; rewards were credited multiple times before the balances were decremented. Combines reward accounting with a reentrancy seam. https://rekt.news/penpie-rekt
