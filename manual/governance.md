# Governance

Covers on-chain governors (Compound Bravo shape, OpenZeppelin Governor, custom DAOs), token
voting with delegation/snapshots, timelock controllers, multisig-controlled treasuries, and
any "propose → vote → execute" flow that can spend protocol funds or upgrade contracts. The
defining property: **the attacker's goal is to become a legitimate executor**, so the
questions are about vote acquisition and the execute path, not about code correctness.

## Threat model

| Actor | Capital | Txs | Goal |
|---|---|---|---|
| Flashloan vampire | fee only | 1 | Borrow voting tokens, delegate, propose+vote to self, execute, repay — all atomically (Beanstalk) |
| Snapshot staker | the stake | 2 | Stake right before the snapshot and unstake after, capturing a vote with no time at risk |
| Proposal sniper | threshold tokens | 2 | Propose a benign-looking proposal ID that resolves to different calldata at execute (calldata changed after voting) |
| Timelock bypasser | one role | 1 | Reach the executor without the delay: `admin` on the timelock, a `Guardian` pause, or a proposal that calls `updateDelay(0)` |
| Vote-buyer | tokens | many | Acquire 51% on a low-float token (or via a lending market, then vote then dump) |
| Malicious delegate | delegation | 1 | Use delegated votes *and* sell the underlying before execution (vote without skin) |

The severity hinge: **does the attacker need to hold the tokens through execution, or can the
vote be manufactured in the same block it is cast?** Anything stackable in one tx is a
protocol bug; anything requiring a real 51% accumulation is a design statement ("the token is
concentrated") unless a specific mintable/bridgeable supply path short-circuits it.

Sources: https://github.com/transmissions11/solcurity ; https://github.com/Consensys/smart-contract-best-practices

## Asset flow map

```
token balance --delegate--> voting power (checkpointed per block / snapshot)
                                 |
propose (threshold) --> VotingDelay --> vote --> VotingPeriod --> TimelockDelay --> execute
                                                       |                              |
                                                quorum must be met              calls any target
                                                       |                              v
                                                  treasury / proxy admin / protocol params
```

Four thin points:
1. **Power is checkpointed at a block, not at "now".** `getPriorVotes(account, blockNumber-1)`
   is the standard guard; a governance that reads `balanceOf` at vote time is flashloanable.
2. **The proposal hash is fixed at propose time — or is it?** If `execute` recomputes calldata
   from a mutable external source (a registry, a `proposalData[proposalId]` that an admin can
   change), you can vote on one thing and execute another.
3. **The quorum is a function of total supply, which can be changed.** Minting supply raises
   the quorum (DoS) or, if the mint is attacker-controlled, is free votes.
4. **The executor is more powerful than the vote.** A governor that can call
   `timelock.updateDelay`, `upgradeTo`, or `setImplementation` can be captured permanently by
   one passing proposal — check whether those selectors are *excluded*.

## The 12 questions that find most criticals here

1. **Is voting power read at a past block or at `block.number`/`block.timestamp`?** Grep
   `getCurrentVotes`, `balanceOf(msg.sender)` inside `castVote`. Power from the current block
   is flashloanable in one tx: borrow → delegate → propose → vote → execute → repay.
2. **Is there a minimum holding/vesting period between delegation and voting?** Beanstalk's
   fix was a delay before Stalk counted. Without one, the second half of question 1's answer
   is "no mitigation exists".
3. **Can a single proposal both propose and execute within the voting delay?** Check that
   `VotingDelay >= 1` block *and* that `propose` cannot target `execute` with a `proposalId`
   that has not been through the period (the "self-executing proposal" recursion).
4. **Does `execute` hash the calldata or recompute it?** Show the exact `keccak256(targets,
   values, calldatas, descriptionHash)` at propose, and the same at execute. Any divergence
   (encoding, array length, mutable source) is a critical.
5. **Can the proposal's calldata be mutated after the snapshot?** Look for
   `proposals[id].calldata = x` settable outside `propose`, and for an off-chain "proposal
   registry" that the governor reads at execute.
6. **What can the timelock's `admin` do, and who is it?** If `admin` can `execute` directly
   (bypassing delay) or `grantRole(TIMELOCK_ADMIN_ROLE)` in one tx, the delay is decorative.
   OZ's `TimelockController` deliberately makes `admin` a role that must renounce itself —
   verify it was renounced.
7. **Is `quorum` computed from `totalSupply` at a snapshot or live?** Live quorum lets a
   flash-mint/bridge-mint event block all governance (griefing DoS) or lower the threshold.
8. **Can a proposal call `updateDelay`, `setVotingDelay`, `setQuorum`, or `upgradeTo`?** These
   should be excluded selectors or go through a longer delay; otherwise one proposal captures
   governance permanently.
9. **Is vote withdrawal/recast allowed, and can it be used to break quorum at the last block?**
   `castVote` → `castVote` with a different support is standard; the bug is a recount that
   counts both.
10. **Does delegation allow double-counting (delegate to self while delegating away)?** Check
    `_moveDelegates(delegates[src], delegates[dst], amount)` on every transfer — a missing
    move on `transferFrom` gives the same tokens two votes.
11. **Can votes be cancelled or the proposal deleted after voting by a privileged actor?**
    `cancel()` callable by the proposer after votes are cast is a griefing vector (users' gas +
    a passed proposal dropped).
12. **Does the executor verify the *caller* is the governor, and the target is the timelock?**
    A `TimelockController` with `PROPOSER_ROLE` granted to an EOA, or a governor whose
    `execute` is public without the `_isCallerGovernance` check, is an immediate takeover.

Sources: https://docs.openzeppelin.com/contracts/4.x/governance ; https://secureum.substack.com/ (Governance)

## Invariant catalogue

```solidity
// I1 — votes cannot be manufactured within one block
assert(votingPowerUsed(propId, voter) <= balanceAt(voter, propId.snapshotBlock));

// I2 — the executed call is byte-identical to the proposed call
assert(keccak256(abi.encode(targets, values, calldatas, descHash)) == proposals[id].hash);

// I3 — no path reaches the treasury/upgrade without the full delay
assert(executionTime >= proposalTime + votingDelay + votingPeriod + timelockDelay);

// I4 — governance-critical setters are not reachable by a single ordinary proposal
assert(!containsSelector(calldatas, [updateDelay, setImplementation, grantRole(ADMIN)]));

// I5 — delegation accounting is conserved
for all transfers: Σ delegatedVotes == Σ balances;                    // no double count

// I6 — quorum cannot be raised or lowered by an unprivileged actor
assert(quorum() == f(totalSupplyAt(snapshotBlock)));

// I7 — cancellation cannot follow vote casting
assert(!(state == Defeated || state == Succeeded) || !cancelable(proposer));
```

I1 is the one-line test that decides whether a governor is flashloanable. I3 is a *manual*
trace: list every function that moves funds and confirm each is behind the timelock.

## Known-loss table

| Bug class | Typical loss | Examples |
|---|---|---|
| Flashloan governance takeover of a fund-holding protocol | entire treasury, $100M+ | **Beanstalk** 2022-04, ~$182M (flashloaned stables → instant Stalk → BIP-18 drained the Silo) |
| Vote inflation by self-granting proposals | treasury slice, ~$1M | **Tornado Cash** 2023-05 (proposal minted the attacker governance votes, then withdrew) |
| Token-majority acquisition of a low-float DAO | treasury | **Build Finance DAO** 2022-02, ~$470k (attacker acquired majority, proposal to mint + drain) |
| Governance-approved but buggy reward accounting | $80M+ misallocated | **Compound** 2021-09 (COMP distribution bug after a proposal; resolved by governance, not a bounty) |

Sources: https://rekt.news/leaderboard/ ; https://blog.beanstalk.money/ (post-mortem) ; https://github.com/SunWeb3Sec/DeFiHackLabs

## Where reviewers waste time

- **"Governance is centralised" / "a whale can pass anything"** — design. Reportable only with
  a mechanism: mintable supply, borrowable voting tokens, or a snapshot that can be
  front-run.
- **Proposal-threshold and voting-period constants** — parameter QA.
- **Re-deriving OZ `Governor` counting logic** — the governor base is audited; hunt the
  override (`_castVote`, `_quorumReached`, `_execute`) and the custom token's `_moveDelegates`.
- **Signature-based voting (`castVoteBySig`) replay** — check the domain separator once; if
  present and chainId-bound, move on.
- **Event/log indexing and subgraph correctness** — off-chain, QA.
- **Multisig threshold composition** ("3-of-5 includes two team members") — trust assumption
  in one line, unless a signer is a contract the attacker can drain.

## Reportability test

**Critical**: an unprivileged actor can cause the treasury/upgrade path to execute without
holding the tokens for the required period, or can execute calldata that differs from what was
voted on. Beanstalk qualifies because the deposit→Stalk conversion was instantaneous.

**High**: a single-passing-proposal capture (proposal can call `updateDelay`/`upgradeTo`);
vote power double-count on transfer; quorum manipulation that blocks all governance.

**Medium**: cancellation after voting; late-quorum DoS with a bounded cost.

**QA**: "no timelock on parameter X" where X is not a fund/upgrade path; "quorum too low".

**Rejected as "admin can do X"**: the standard rejection is "the governor is the admin by
design". Counter only if the *attacker can become the governor cheaper than the value at
stake* — give that number: "cost to reach quorum = `quorum × price` = $X, treasury = $Y".

**Rejected as "known issue"**: "flashloan governance is a known risk of token voting" is
sometimes argued. It is only "known" if the protocol documents a mitigation (delay, snapshot,
lock) and the code implements it. If the mitigation exists in docs but not in code — that is
the finding, and it is a strong one.

Sources: https://immunefi.com/immunefi-vulnerability-severity-classification-system-v2-3/ ; https://docs.code4rena.com/awarding/judging-criteria/severity-categorization
