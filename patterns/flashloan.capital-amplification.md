# flashloan.capital-amplification

**When to look for this:** any threshold, weight, quorum or price decision that is evaluated *inside the same transaction* in which the attacker's capital can arrive and leave — voting power, deposit-based borrow limits, liquidity-based rewards, "holder" snapshots taken at `block.number`, or a price that scales with a balance the attacker can rent.

## Shape of the bug

The protocol assumes the caller's balance at execution time reflects real economic stake. Flash loans break that assumption at zero cost: `totalAssets` can be `1e30` for one block and `0` the next, so any decision that keys on the *current* balance — a governance vote, a "whale" tier, a liquidity-mining multiplier, a borrow limit derived from a deposit, a collateral ratio denominated in a token the attacker just borrowed — can be satisfied for the price of gas and a 0.09% fee. The bug is not in the flash loan: it is in a check whose input is not time-locked, snapshot-based, or commit-revealed.

## Where it lives

- Governance: `castVote` weighting by `balanceOf` at vote time, or proposal execution that re-reads balances (Beanstalk)
- Lending: borrow limits that include deposits made in the current block, or `deposit → borrow` with no cooldown
- Liquidity mining: reward multipliers from `balanceOf` at claim time
- Auctions / Dutch auctions: bid size validation against current balance
- Vaults: "whitelist if you hold X" gates, tier systems
- Any `require(balanceOf(msg.sender) >= X)` gate that unlocks a privileged action

## Smell list

1. `balanceOf(msg.sender)` / `getVotes(msg.sender)` read in the same call that casts a vote or executes a proposal, with no `getPastVotes(...block.number - 1)` or snapshot id.
2. A proposal/execution path where `proposalId`'s state can be advanced within one transaction (propose + vote + execute).
3. `deposit` immediately followed by `borrow`/`withdraw` in one transaction with no per-block `lastDeposit` check.
4. Reward multiplier or tier derived from `balanceOf` at claim time rather than from a stored, time-averaged stake.
5. `require(amount >= minLiquidity)` where `minLiquidity` is meant to prove economic commitment.
6. An auction that validates a bid by `token.balanceOf(bidder)` instead of escrowed funds.
7. Governance `quorum` computed from `totalSupply` that the attacker can inflate (mint via the same protocol).
8. Any "one transaction" flow that both creates and consumes an eligibility condition.

## Grep / search strings

```bash
rg -n --glob '*.sol' 'getVotes\(|getCurrentVotes|balanceOf\(msg\.sender\)\s*>=|checkpoints|getPastVotes'
rg -n --glob '*.sol' 'function (castVote|propose|execute|queue)\('
rg -n --glob '*.sol' 'snapshot|blocknumber|block\.number'
rg -n --glob '*.sol' 'minLiquidity|minBalance|tier|whitelist|eligib'
rg -n --glob '*.sol' 'flashLoan|IERC3156|executeOperation'
```

## Invariants to break

1. `assert(votingPower == snapshotPower(proposalSnapshot))` — a vote's weight must equal the weight at the proposal snapshot, not at vote time.
2. `assert(borrowLimit(account after deposit+borrow+withdraw in one tx) == borrowLimit before)` — capital that arrives and leaves in the same transaction must have zero effect.
3. `assert(rewardMultiplier <= f(timeWeightedStake))` — multipliers must not be reachable with a one-block stake.
4. `assert(quorumReached implies sum(snapshotVotes) >= quorum)` where `snapshotVotes` are taken at a block before the proposal.
5. `assert(protocolSolvency)` after a full flash-loan-sized round trip.

## Attack recipe

1. Identify the decision function and its eligibility input. Determine whether the input can be created in the same transaction (a transfer in, a deposit, a borrow, a mint).
2. Size the flash loan to the threshold (quorum, min liquidity, price impact) — often 10-100x the attacker's own capital.
3. In one transaction: flash-borrow → make the input true (transfer/deposit/mint/vote) → execute the privileged action (pass a proposal that transfers the treasury, borrow against the inflated collateral, claim the reward) → unwind → repay.
4. For governance: propose, vote with the flash-loaned weight, and execute — or queue a proposal that is already passed by the time anyone sees the mempool (Beanstalk took two transactions in one block via a malicious proposal).
5. Withdraw the proceeds in a different asset than the one borrowed, so the flash lender's repayment does not expose the profit.

## False positives

- Voting power comes from `ERC20Votes.getPastVotes(account, snapshot)` with a snapshot at least one block before the proposal, and execution requires a timelock.
- Deposits have a same-block lock (`require(block.number > lastDeposit[msg.sender])`) or an unbonding period.
- The threshold is denominated in a token that cannot be flash-borrowed (protocol-owned, vested, or non-transferable).
- The eligibility check uses a TWAP/median of balances over hours.
- The action has an off-chain/manual approval step after the on-chain threshold.

## Confirmed examples

1. **Beanstalk, 2022-04-17** (Ethereum, $181M moved, ~$76M kept). The attacker flash-borrowed ~$1B in stablecoins, deposited into Beanstalk to obtain ~$80M of Stalk (governance weight), and voted on a malicious BIP that transferred the protocol's assets to them — all inside one transaction, because voting power was read from the current deposit balance. https://rekt.news/beanstalk-rekt
2. **Harvest Finance, 2020-10-26** (Ethereum, ~$24M): the manipulation was only profitable because the required capital was rented in one transaction; the protocol's valuation assumed the caller's deposits represented real capital at risk. https://rekt.news/harvest-finance-rekt
3. **PancakeBunny, 2021-05-19** (BSC, $45M). The attacker used flash loans to manipulate the BUNNY/BNB pricing used for minting rewards and then dumped, collapsing the reward token. Amplification was structural: the mint rate depended on an intra-block price. https://rekt.news/pancakebunny-rekt
