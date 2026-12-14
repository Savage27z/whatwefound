# reentrancy.cross-function

**When to look for this:** two (or more) functions in the same contract share state — `deposit`/`withdraw`, `stake`/`unstake`, `harvest`/`emergencyWithdraw`, `borrow`/`repay` — and the intermediate state created by function A's external call is observable/usable by function B.

## Shape of the bug

A single-function reentrancy guard is not enough. Function A updates state X *after* an external call; the callback calls function B, which reads X (or a derived value) and performs an action that assumes X is final. Classic shapes: (a) `harvest()` credits rewards from `balanceOf(this)` before the pending fee accounting is settled, and the callback calls `harvest()` again (double-credit); (b) `withdraw` decrements `userBalance` after the transfer while `emergencyWithdraw` has *no* such check and pays from `totalStaked`; (c) `deposit` increments `totalDeposits` after pulling tokens, so a hook callback can call `withdraw` and redeem the not-yet-counted deposit (double spend across functions); (d) A marks `processed[id] = true` only after the payout and B (or A itself on a second id) reads a stale aggregate.

## Where it lives

- MasterChef-family `harvest`/`deposit`/`withdraw`/`emergencyWithdraw`
- Lending: `repay` ↔ `withdraw`, `supply` ↔ `borrow`, `liquidate` ↔ `withdraw`
- Reward distributors with `batchHarvest*` loops
- Bridges: `claim` ↔ `refund`
- Migration functions that pull tokens from an old contract into a new one

## Smell list

1. `nonReentrant` applied to `deposit`/`withdraw` but *not* to `harvest`, `emergencyWithdraw`, `claimAll`, `batchHarvestMarketRewards`.
2. A function that pays out from a contract-wide aggregate (`totalStaked`, `balanceOf(this)`) rather than a per-user balance, reachable during another function's external call.
3. Distinct guards per function (`reentrancyGuard1`, `reentrancyGuard2`) or a guard that only covers `msg.sig` of the entrypoint.
4. A `for` loop over user-supplied market/account arrays with external calls inside, where the loop index/array can be re-entered.
5. Accounting finalisation (`totalSupply`, `accrued`, `debt`) written after the call while a second function uses the same variable without the write.
6. An "emergency" path documented as "no rewards, no checks" that still moves principal.
7. `try/catch` around the external call so a partial failure leaves state half-updated, and the catch path lets the caller retry.

## Grep / search strings

```bash
rg -n --glob '*.sol' 'nonReentrant|_status|locked'
rg -n --glob '*.sol' 'function (emergencyWithdraw|emergencyExit|harvest|claimAll|batchHarvest\w*|migrate)\('
rg -n --glob '*.sol' 'balanceOf\(address\(this\)\)|totalStaked|totalDeposits'
rg -n --glob '*.sol' 'for\s*\([^)]*\)\s*\{[^}]*\.(call|transfer|safeTransfer)'
```

## Invariants to break

1. `assert(sum(userBalances) <= token.balanceOf(this))` after any sequence across *all* entrypoints (not just the guarded ones).
2. `assert(totalRewardsPaid <= rewardBudget)` after a re-entrant `harvest` sequence.
3. `assert(totalStaked == token.balanceOf(this))` — an emergency path must not move principal out while `totalStaked` still counts it.
4. `assert(callbackActive == false || canMutate == false)` — during any callback, no entrypoint may mutate the shared aggregate.

## Attack recipe

1. Enumerate every function that reads the shared aggregate and confirm which ones lack the reentrancy guard.
2. Deposit the minimum. Trigger the guarded function whose external call you control (a hook token, or a `harvest` that transfers to you).
3. Inside the callback, call the *unguarded* function that pays from the aggregate (e.g. `harvest` twice, `emergencyWithdraw`, `claimAll`, `batchHarvestMarketRewards` with a duplicated market id).
4. Exit the callback; the outer frame finalises its accounting on top of the already-drained aggregate — the pool is left short by the amount you took.
5. Repeat with a larger position, or loop the array argument to multiply the effect within one transaction.

## False positives

- One lock covers *all* mutating entrypoints (`lock` at the top of every function, even if the modifier name differs).
- The unguarded function is economically bounded and repays exactly what it took (`emergencyWithdraw` does not pay rewards and zeroes the stake).
- The aggregate is updated before the call in every path.
- Rewards are paid from a pre-funded per-user allowance, so double-credit is impossible.

## Confirmed examples

1. **Penpie, 2024-09-03** (Ethereum/Arbitrum, $27M). `batchHarvestMarketRewards` and the per-market harvest path could be entered with an attacker-registered market; while the harvest loop was paying out, the malicious market re-entered so rewards were credited more than once before the staking balances were decremented. https://rekt.news/penpie-rekt
2. **Orion Protocol, 2023-02-02** (Ethereum/BSC, ~$3M). Two broker functions shared the internal balance mapping; the attacker re-entered from the token callback into a different function than the one that had already credited them, withdrawing the same balance twice. https://rekt.news/orion-protocol-rekt
3. **Cream Finance, 2021-08-30** (Ethereum, $18.8M): `borrow` and `repay` shared the market's accounting, and the AMP hook re-entered `borrow` while the previous borrow's bookkeeping was still pending. https://rekt.news/cream-rekt
