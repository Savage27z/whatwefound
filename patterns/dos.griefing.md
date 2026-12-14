# dos.griefing

**When to look for this:** an action that is cheap for an attacker to block and expensive, time-critical or irreversible for the protocol — a refund/claim that one party can hold open, an auction that cannot settle, a borrow/repay blocked for a specific account, a liquidation that can be front-run into a revert, or a native-ETH send to a contract that refuses it.

## Shape of the bug

The attacker pays a small, one-time cost to make a protocol path unusable for someone else, either permanently (state cannot be unwound) or in a critical window (settlement, liquidation, refund deadline). Typical mechanics: (a) a payout loop with `require(ok)` where one recipient reverts, blocking every other claim (Akutar left ~$34M unclaimable this way); (b) a "close/settle" function callable by anyone that a griefer calls with an undesired state, or that cannot run because a single party refuses to act (missing force-settle fallback); (c) an approval/`transferFrom` that fails because the account's balance was inflated by 1 wei to cross a boundary (Compound forks' "cannot repay full debt" dust problems); (d) `payable(addr).transfer()` to a contract with a reverting `receive`, permanently blocking a state transition; (e) an `onlyOwner` rescue with no fallback so a lost key bricks the funds; (f) block-stuffing/self-liquidation to prevent someone else's liquidation.

## Where it lives

- Refund/claim contracts (auctions, raises, airdrops) with per-recipient sends in a loop
- Auctions with `settle()`/`finalize()` and no `forceSettle` timeout path
- Withdrawal queues or `closePosition()` where any single account can stall the queue
- Anything calling `transfer`/`send` to an address provided by a user
- Liquidation and oracle-update paths where a keeper can be priced out
- NFT/public-goods "withdraw if you win" flows

## Smell list

1. `payable(x).transfer(v)` / `require(ok)` in a loop where `x` comes from participants (one reverting receiver blocks all).
2. `settle()`/`close()` that can only be called with state the attacker controls (e.g. requires `highestBidder`-only, or requires all participants to have claimed first).
3. A `while`/`for` that iterates over *pending* items and processes one per call with no skip/abandon path.
4. An escrow where a single participant's refusal to act blocks release (no timeout).
5. `require(balance == 0)` after a transfer loop (dust makes the requirement unsatisfiable — Compound's `repayBorrowBehalf` "full repayment" bug).
6. `require(msg.sender != address(0))` style guards that a griefer can satisfy to consume a one-shot slot (e.g. claiming a "first" registration).
7. Privileged rescue function whose failure mode is `selfdestruct`/`transfer` to a fixed address.
8. Refund logic that pays the *last* claimant from a shared pool without reserving their share (first-come-first-served depletion).

## Grep / search strings

```bash
rg -n --glob '*.sol' '\.transfer\(|\.send\(' | rg -i 'refund|payout|withdraw|bid|claim'
rg -n --glob '*.sol' 'function (settle|finalize|close|closeAuction|endSale|endAuction)\('
rg -n --glob '*.sol' 'require\(.*balance\s*==\s*0'
rg -n --glob '*.sol' 'while\s*\(|for\s*\(.*pending'
rg -n --glob '*.sol' 'forceSettle|timeout|grace\s*period|emergencyClose'
```

## Invariants to break

1. `assert(allParticipantsCanWithdraw)` — inject one participant whose `receive` reverts; every other participant must still be able to withdraw.
2. `assert(settleSucceedsAfterTimeout)` — after `deadline + grace`, settlement must not depend on any participant's cooperation.
3. `assert(fullRepayIsPossible)` — after hundreds of interest accruals, an exact-full repayment path still exists (and a 1-wei griefing deposit cannot block it).
4. `assert(escrowSolvent)` — the refund pool covers all outstanding claims independent of claim order.

## Attack recipe

1. Find a path where one non-cooperating party or one reverting recipient blocks the whole flow (settlement, refund batch, queue drain).
2. Become that party as cheaply as possible: register with a contract whose `receive` reverts, place a 1-wei bid to become `highestBidder`, or become the sole occupant of a queue slot.
3. Wait for the time-critical window (auction end, liquidation window, raise deadline) and let the flow stall.
4. Profit indirectly: buy the stalled users' claims at a discount, or demand a payment to unlock (extortion), or exploit the fact that a delayed liquidation means the position keeps accruing to you.
5. For the dust variant: inflate the target's debt by 1 wei so their "repay all" transaction always reverts, then liquidate them.

## False positives

- Payouts use a pull-payment pattern (`pendingWithdrawals[user]` + independent `withdraw`) so one reverting receiver cannot affect others.
- A `forceSettle`/timeout path exists (e.g. `if (block.timestamp > deadline + 7 days) owner may settle`).
- The send uses `call{value:}` with the failure recorded rather than reverted (`try` or `ok` stored).
- The queue processes items with a skip-on-failure loop and a `cancel(id)` escape hatch.
- The "grief" costs more than the value it blocks (e.g. requires a full bid that is forfeited).

## Confirmed examples

1. **Parity multisig, 2017-11-06** (Ethereum, ~514k ETH frozen). Calling `initWallet` on the shared library triggered `selfdestruct`; every wallet delegating to it lost its code path and its funds became permanently unwithdrawable. A one-transaction, cheap action bricked the flow for every user. https://blog.openzeppelin.com/parity-wallet-hack-revisited-25d734b0f16d
2. **Qubit Finance, 2022-01-27** (BSC, $80M): the bridge's `deposit` accepted a "token" that could not be transferred yet still minted, i.e. a path whose success depended on a counterparty that never delivered — the failure was silent rather than reverted, which is the same "unchecked external outcome" that griefing exploits in reverse. https://rekt.news/qubit-rekt
3. **SWC-113 – DoS with Failed Call** (registry): one failing external call in a batch leaves the contract unable to progress; the reference implementation is a `transfer` loop where a single rejecting recipient blocks all payouts. https://swcregistry.io/docs/SWC-113
