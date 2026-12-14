# Staking / Restaking

Covers liquid staking tokens (Lido/Rocket/Jito shape), native staking program wrappers,
restaking operators/AVSs (EigenLayer shape), reward-claim contracts, and "lock-to-earn"
staking games (veTokens, gauge staking, emission farms). The defining property: **a share
represents a future claim on a pool whose size only the protocol can measure** — pooled ETH,
a validator set, or an emission schedule. Value leaks where the measurement lags the event.

## Threat model

| Actor | Capital | Txs | Goal |
|---|---|---|---|
| Emission farmer | the stake | 2 in one tx | Stake before a reward distribution and unstake after, capturing emissions with no time at risk (JIT staking) |
| Share-price manipulator | flashloan | 1 | Inflate the LST exchange rate (donation, fake validator rewards) and borrow against it |
| Reward-claim replayer | one valid signature/claim | 2 | Re-submit a claim (no nonce/epoch binding), or claim for another address |
| Slashing opportunist | stables | 1 | Redeem from the LST immediately before a known/triggerable slashing hits the pool |
| Restaking operator attacker | operator registration + small stake | 1 | Register an AVS task, satisfy it with a forged proof, withdraw before the challenge window |
| Key compromiser | a validator/deployer key | 1 | Mint unbacked LST shares by pushing a fake balance into the pool accounting |

Two severity anchors:
- **A slashing is a designed loss**, not a bug. The bug is *who* bears it — if the exit path
  lets a redeemer leave at the pre-slashing rate, the loss is pushed onto the remaining
  stakers, and that is a real (usually High) finding.
- **Restaking concentrates the same ETH across many AVSs.** A single AVS bug that slashes
  restakers is a protocol loss even though the AVS contract is "someone else's code" — scope
  wording decides, and it is usually in scope because the restaking protocol chose the AVS.

Sources: https://github.com/transmissions11/solcurity ; https://secureum.substack.com/

## Asset flow map

```
staker --ETH--> deposit pool (buffered ether)
                   |
                   |-- allocate --> validators (32 ETH each) / beacon chain
                   |                     |-- rewards ---> totalPooledEther up (rate up)
                   |                     └── slashing ---> totalPooledEther down (rate down)
                   v
              shares (stETH shares, rETH rate, jitoSOL pool)   <-- the LST
                   |
                   |-- withdraw queue (request → claim after exit epoch)
                   v
              secondary market (Curve/Uniswap pool) — the LST's *visible* price
```

Three thin points:
1. **`totalPooledEther = buffer + deposited + beaconBalance(cl)`.** The CL balance is a report,
   not a computation. Whoever can influence the report (oracle, accounting contract, a
   permissionless `report`) controls the exchange rate — that is the "fake rewards" mint.
2. **The withdraw queue is a FIFO with a delay.** Any event that changes the rate *during* the
   delay is a value transfer between the leaving and the staying cohort. Front-running a
   slashing by requesting withdrawal is the attack; the defence is a per-request rate snapshot.
3. **The LST trades at a market price and at a protocol price.** Borrowing against the market
   price plus redeeming at the protocol price is the depeg/liquidity exploit — the two must be
   the same or the haircut must be explicit.

## The 12 questions that find most criticals here

1. **Can the exchange rate be moved between `deposit` and `withdraw` in one tx?** For pooled
   staking this means: is there any permissionless `report`/`donate`/`rebase` that changes
   `totalPooledEther` (or the share count) without staking? A single `transfer` to the pool's
   balance, counted in the rate, is the whole attack.
2. **Is there a minimum stake duration or a next-block lock?** Without one, `stake → collect
   emission → unstake` in one block is free yield. Check `lastUpdate`/`epoch` boundaries on
   the reward math, not on the deposit function.
3. **Does the reward index update before or after the stake is added?** If the staker is
   credited with the *full* current epoch's reward on a stake made 1 second before the epoch
   ends, emissions are diluted but the attacker captures the whole share. The index must be
   checkpointed per user *before* their balance changes.
4. **Is the claim replayable?** `claim(uint256 amount, bytes sig)` must bind
   `(chainId, contract, user, epochId, amount)` and consume a nonce/merkle leaf. Missing any
   field is a duplicate-spend (see `logic.replay-duplicate`).
5. **Can a claim be made for another address, or can `msg.sender` be substituted?** Look for
   `merkleProof` verification without `keccak(msg.sender, ...)` in the leaf, and for claims
   settling to `_recipient` supplied by the caller with no signature over it.
6. **Does the exit path price the withdrawal at the request rate or the claim rate?** If
   `claim()` recomputes `shares * currentRate`, everyone in the queue is exposed to rate drops
   — and the last claimant absorbs the slashing. If it snapshots at request, the protocol
   absorbs it. Neither is "safe"; the finding is a mismatch between the two cohorts.
7. **Is slashing simulated/handled at all?** Grep for `slash`, `decreaseRate`,
   `reportLoss`. If none exist, a real slashing makes `totalPooledEther < sum of claims` and
   the vault is insolvent with no code path for it — a design finding worth stating.
8. **Can a restaking operator's stake be counted twice across AVSs?** `operatorShares >= Σ
   delegatedToAVS` must hold; a missing decrement on `undelegate` lets one 32-ETH stake secure
   unbounded AVS work with no skin in the game.
9. **Is an AVS task's proof verified against the *current* operator set, and does the
   challenge window overlap the withdrawal delay?** If operators can withdraw faster than the
   challenge period, an invalid task is unfalsifiable — the loss is the AVS's, and the "trust"
   is unbacked.
10. **Does the staking token's transfer hook re-enter the pool?** ERC777/ERC1155/ERC20 with
    `_beforeTokenTransfer` overrides in a lock-to-earn contract: `withdraw → transfer →
    hook → withdraw` before the lock is cleared. CEI check on `stakes[user]`.
11. **Are emissions funded from a budget or minted?** If minted from a `MINTER_ROLE` whose
    rate can be changed by governance with no cap, the token's inflation is a governance
    finding (usually informational, but state the cap).
12. **Is the LST's market price used as an oracle anywhere the protocol also controls?**
    A protocol that both holds the LST and prices collateral with the LST/ETH pool can
    sandwich its own pool to liquidate its own users.

Sources: https://secureum.substack.com/ ; https://github.com/crytic/building-secure-contracts

## Invariant catalogue

```solidity
// I1 — shares always claim exactly the pooled assets
assert(convertToAssets(totalShares) == totalPooledEther());        // tolerance: 1 wei

// I2 — the rate only moves by rewards, slashing, or fees — never by a transfer
uint256 r0 = exchangeRate();
token.safeTransfer(address(pool), 1 ether);
assert(exchangeRate() == r0);

// I3 — rewards distributed <= rewards accrued by the protocol
assert(Σ claimed(epoch) <= emissionsFor(epoch) + carryOver);

// I4 — no double claim
for all (user, epoch): claims(user, epoch) <= 1;

// I5 — the exit queue never promises more than the pool holds
assert(Σ pendingWithdrawals + Σ sharesOutstanding * rate == totalPooledEther());

// I6 — restaked exposure is counted once
assert(operatorStake(op) >= Σ avs.delegatedStake(op, avs));

// I7 — lock accounting: unlockable only after the basis timestamp
for all u: now >= stakes[u].unlockAt || stakes[u].amount == 0;
```

I2 is the whole liquid-staking class. I7 is the whole lock-to-earn class (a `withdraw` that
zeroes `amount` before the transfer out is the CEI violation a reentrancy needs).

## Known-loss table

| Bug class | Typical loss | Examples |
|---|---|---|
| Compromised mint/deployer key on a staking derivative | $10M–$100M, then dumped via a lending market | **Ankr aBNBc** 2022-12, ~$15M (unbounded `mint` from a leaked deployer key, collateralised on Helio) |
| Hot-wallet / infra key compromise (staking service operators) | exchange hot wallets, $40M+ | **Stake.com** 2023-09, ~$41M (private key compromise, BNB/BTC/ETH hot wallets) |
| Fake reward accounting / share-price inflation | pool TVL | no flagship mainnet case for LSTs specifically; the primitive is identical to the vault inflation class (**Hundred** 2023-03) |
| Slashing pushed onto remaining stakers by fast exit | cohort-sized, hard to attribute | recurring in post-slashing analyses of pooled staking; usually treated as design |
| Restaking AVS invalid-task payout | AVS stake, capped by challenge window | class is young (2024–2026); no single six-figure public loss yet |

The honest note: staking's headline losses come from **key compromise**, not from the reward
math. Spend your key-management questions on the `MINTER_ROLE`/`OWNER` set and the upgrade
path; spend the arithmetic questions on the reward index.

Sources: https://rekt.news/leaderboard/ ; https://github.com/SunWeb3Sec/DeFiHackLabs

## Where reviewers waste time

- **Emission-rate parameter tuning** ("100 tokens/block may be too high") — governance
  parameter, QA.
- **Rebase implementation conformance** (stETH shares vs balance rounding to 1 wei) — QA
  unless the rounding is used in a borrow limit.
- **Validator client / consensus-layer risk** ("the CL client could have a bug") — out of
  scope for a contract audit; note it once.
- **`stake`/`unstake` gas and batch-size limits** — QA.
- **Re-verifying that `transfer`-based rewards are disabled** when the pool already excludes
  `balanceOf` from the rate — check once, move on.
- **Merkle-tree construction** for distributor contracts — the tree generator is off-chain;
  the on-chain bug is always the missing leaf binding, not the sorting convention.

## Reportability test

**Critical**: unprivileged address mints shares/rewards without depositing, or redeems above
the current rate, and the shortfall lands on other stakers. Include the rate before/after and
the cohort that pays.

**High**: JIT-staking that captures a full epoch's emissions with a 1-block lock (quantify:
`emission × nPools`); a withdrawal queue that lets the leaver choose the better of two rates;
an operator set that can double-count restaked stake.

**Medium**: throughput/liveness (a full queue blocking deposits); reward-index drift by
rounding in a single pool.

**QA**: "APY is not guaranteed", "slashing exists", "the operator set is permissioned" — trust
statements. Convert them: "the operator set is permissioned *and* a single operator can
authorize any AVS task alone" is a critical centralisation claim, and must be written as a
single-operator-drains-the-AVS scenario.

**Rejected as "theoretical"**: slashing scenarios. Counter with a PoC that uses the
protocol's own `reportLoss`/`slash` entry point — if that function exists and is callable by
a registry, the loss is executable, not hypothetical.

Sources: https://immunefi.com/immunefi-vulnerability-severity-classification-system-v2-3/ ; https://docs.code4rena.com/awarding/judging-criteria/severity-categorization
