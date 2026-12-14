# staking — reward-per-share invariant harness

A Synthetix-style `rewardPerToken` staking contract whose **stake shares are
transferable**. Making the position transferable is the point: it forces the reward
debt to be settled on `transfer` as well as on stake/unstake, which is a classic bug
class (`_beforeTokenTransfer` without `updateReward`).

```
staking/
├── foundry.toml
├── src/
│   ├── MockERC20.sol
│   └── StakingRewards.sol    # the system under test
└── test/
    ├── handler/StakingHandler.sol
    ├── StakingInvariants.t.sol
    └── StakingUnit.t.sol
```

```bash
forge build && forge test -vv
```

## The accounting model

```
earned(a)  = balanceOf(a) * (rewardPerToken() - userRewardPerTokenPaid[a]) / 1e18 + rewards[a]
rewardPerToken() = stored + (min(now, periodFinish) - lastUpdateTime) * rewardRate * 1e18 / totalSupply
totalFunded - totalClaimed == rewardToken.balanceOf(this)     (exact)
```

`notifyRewardAmount` funds a fixed 7-day window at `amount / duration` per second; the
unspent tail of a previous window is dropped, which is what keeps the custody identity
exact.

## Invariants

| Invariant | What it means | Why an auditor cares |
| --- | --- | --- |
| `invariant_claimableNeverExceedsFunding` | `Σ (earned(a) + ghostClaimed[a]) ≤ ghostFunded`, and `rewardToken.balanceOf(staking) + totalClaimed ≈ ghostFunded` | `sum(claimable) ≤ rewards funded`: the program cannot promise more than it was given, and it actually holds what it promises |
| `invariant_rewardDebtMatchesReferenceAccrual` | for every actor, `earned(a) + ghostClaimed(a)` equals an **independent reference integral** `∫ balance·d(rewardPerToken)` that the handler maintains, to within per-tick dust | This is the reward-debt consistency check across stake / unstake / **transfer**. If the transfer path forgets to settle either side, the contract's number and the reference diverge |
| `invariant_noFlashStakeInflation` | `ghostFlashRewards == 0` while `ghostFlashProbes > 0` | Flash-stake inflation: staking and claiming inside one block from a clean account must pay nothing. The handler actively probes this instead of hoping the fuzzer finds it |
| `invariant_shareSupplyMatchesBalances` | `totalSupply == Σ balanceOf(actor)` | Share accounting integrity; catches shares minted to nobody or burned twice |
| `invariant_handlerExercisedEveryPath` | stake / withdraw / claim / transfer / fund / warp each succeeded at least once | no vacuous green |

Auxiliary ghosts: `ghostRpt[a]`, `ghostAccrued[a]`, `ghostClaimed[a]`, `ghostFunded`,
`flashRewards`, `flashProbes`, plus per-path counters.

The reference integral is the important idea: the handler does not ask the contract what
it owes, it *recomputes* the reward curve from per-step balances and `rewardPerToken`
deltas, ticking before and after every action. Any divergence is a bookkeeping bug.

## What this does NOT catch

- **Reward-token edge cases.** A fee-on-transfer or rebasing reward token breaks
  custody (`notifyRewardAmount` credits the requested amount). Enable it in `fund` if
  that is in scope; the custody assertion is the detector.
- **Multi-reward / boosted / vote-escrow designs.** One reward token, no gauges, no
  `ve`-style boosts, no bribes.
- **`rewardPerToken` overflow.** `elapsed * rewardRate * 1e18` overflows only for absurd
  rates; there is no decay/`rate *= 0.99` machinery where real Synthetix has had issues.
- **Long-run precision decay.** With `totalSupply` much larger than the funded reward,
  the per-tick floor division loses dust; the invariant tolerates 1e9 wei (~1e-12 of a
  1e21 reward). A protocol with a deliberately tiny emission rate per share needs a
  larger tolerance or a higher `PRECISION`.
- **Lockups, cooldowns, slashing, emergency exit, pause, ownership/admin changes.**
- **MEV / sandwiching reward claims, gas.**

## Pointing it at a real protocol

1. **Target.** The rewards contract itself (`StakingRewards`, a gauge, a `StakingRouter`),
   forked. If positions are NFTs or a separate `StakeToken`, target the token too and
   bind its transfer so the reward hook is exercised.
2. **Bindings.** `stake`, `withdraw`, `getReward`, `notifyRewardAmount` (funding),
   `warp`, and `transfer`/`transferFrom` on the share token. Add a `flashStake` binding
   that stakes and claims in the same block from a clean account — that probe is what
   makes the flash-stake invariant non-vacuous.
3. **Ghost variables to add.**
   - `ghostRpt[user]` and `ghostAccrued[user]` — the reference integral; tick at the top
     and the bottom of every binding, because the balance changes *during* the call.
   - `ghostClaimed[user]` — measured as a reward-token balance delta, never as the
     contract's return value.
   - `ghostFunded` — only incremented when `notifyRewardAmount` succeeds.
   - `flashProbes` / `flashRewards` — so a zero result proves the path ran.
4. **Budget.** ~45 min. The reference integral is ~20 lines and is the whole harness.

## Recorded demonstration: the harness has teeth

Deliberate bug — settle only the sender on a share transfer and forget the receiver:

```solidity
- function transfer(address to, uint256 amount) external updateReward(msg.sender) updateReward(to) returns (bool) {
+ function transfer(address to, uint256 amount) external updateReward(msg.sender) returns (bool) {
```

`forge test --mc StakingInvariantsTest` — **FAILS** (2 of 5 invariants):

```
[FAIL: rewards owed exceed rewards funded: 7066666666666666619500 > 7000000000001000000000] invariant_claimableNeverExceedsFunding
[FAIL: reward debt drifted from the reference accrual: 475671950379048928600 !~= 409005283712382262400 (max delta: 1000000000, real delta: 66666666666666666200)] invariant_rewardDebtMatchesReferenceAccrual
 StakingInvariantsTest invariants (runs: 256, calls: 16384, reverts: 40)
Suite result: FAILED. 0 passed; 1 failed; 0 skipped
```

The receiver's stale `userRewardPerTokenPaid` makes them claim rewards for time before
they held the shares, so the contract promises ~1 % more than it was funded. After
reverting — **PASSES**:

```
[PASS] invariant_claimableNeverExceedsFunding
[PASS] invariant_handlerExercisedEveryPath
[PASS] invariant_noFlashStakeInflation
[PASS] invariant_rewardDebtMatchesReferenceAccrual
[PASS] invariant_shareSupplyMatchesBalances
 StakingInvariantsTest invariants (runs: 256, calls: 16384, reverts: 73)
Suite result: ok. 1 passed; 0 failed; 0 skipped
```

## Notes

- `transfer` applies `updateReward(msg.sender)` **and** `updateReward(to)`; the second
  call sees `lastUpdateTime == now`, so it cannot double-accrue.
- `getReward` returns silently at zero rather than reverting, and `claimCalls` is only
  incremented when a non-zero payout happened — otherwise "claim was exercised" would
  be a lie.
- Intervals where `totalSupply == 0` accrue nothing and are permanently lost: that is
  Synthetix behaviour, and the funding invariant still holds because the reward stays in
  the contract (`balance ≥ funded − claimed`).
