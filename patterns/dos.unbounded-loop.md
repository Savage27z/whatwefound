# dos.unbounded-loop

**When to look for this:** a `for` loop whose bound is a storage array, `totalSupply`, a user-supplied `address[]`, or a mapping-backed list that only ever grows — inside a function that anyone must be able to call (withdraw, claim, distribute, liquidate).

## Shape of the bug

The loop's length is controlled by parties who do not pay for the cost of iterating it. Two failure modes: (a) **gas ceiling** — `for (i = 0; i < holders.length; i++)` in `distribute()` eventually exceeds the block gas limit, so the function reverts forever and the funds inside are frozen; (b) **griefing by growth** — an attacker makes the array long (deposit 1 wei from 10 000 addresses, add 10 000 fake entries) so that the honest caller's transaction becomes unaffordable or reverts, blocking liquidations, claims or an auction's settlement. The related shape is a loop over *external calls*: one reverting recipient (or one that consumes all gas) kills the whole batch.

## Where it lives

- Reward distribution: `distribute()`, `notifyRewardAmount`, `_updateAll`
- Refund/withdraw batches: `processRefunds()`, `batchWithdraw`, `claimAll`
- Liquidation of multiple accounts: `liquidateMany`, `massUpdatePools`
- Bridges/relayers that iterate a validator or pending-message array
- Any `address[] memory users` taken from a caller with no max length

## Smell list

1. `for (uint i; i < users.length; ++i)` where `users` is storage or calldata with no `require(users.length <= MAX)`.
2. A loop that calls an external function per iteration (`.transfer`, `.call`, `token.transfer`) — one reverting/reentrant element blocks or corrupts the batch.
3. `delete` on a huge array (`delete array` in modern Solidity iterates).
4. Array push-only patterns with no removal (`players.push`, `holders.push`) and a loop over the same array elsewhere.
5. `for` over `totalSupply()` or an ERC721 `tokenOfOwnerByIndex` enumeration (unbounded by construction).
6. A `while (true)` with a condition that depends on external state (e.g. `while (report.pending > 0)`).
7. A batch function that returns per-item results but reverts the whole transaction on any single failure (no `try/catch`, no skip).
8. No pagination parameter (`start`, `count`) on a public list-processing function.

## Grep / search strings

```bash
rg -n --glob '*.sol' 'for\s*\(\s*uint(256)?\s+\w+\s*=\s*0?\s*;\s*\w+\s*<\s*\w+\.length'
rg -n --glob '*.sol' 'while\s*\(' 
rg -n --glob '*.sol' 'function (distribute|processRefunds|claimAll|massUpdate\w*|liquidateMany|batch\w*)\('
rg -n --glob '*.sol' '\.push\(' | rg -i 'holder|player|user|participant|pending'
rg -n --glob '*.sol' 'delete\s+\w+\['
```

## Invariants to break

1. `assert(gasUsed(distribute()) < BLOCK_GAS_LIMIT)` for `holders.length == 10_000` — a fuzz over the array length that must not exceed the block gas limit.
2. `assert(withdrawAllSucceeds` even when one recipient reverts`)` — inject a reverting receiver and assert the honest users can still withdraw.
3. `assert(loopBounded)` — every loop over storage has a documented `MAX_*` constant.
4. `assert(refundEscrowSolvent)` after an attacker doubles the participant list with 1-wei entries.

## Attack recipe

1. Find a push-only array that is iterated by a function the protocol needs to succeed (distribution, liquidation, settlement, refunds).
2. Grow it cheaply: many small deposits from distinct addresses, or one contract that registers N entries (if registration is free).
3. Watch the target function's gas: once `N * cost_per_item > block_gas_limit`, it reverts permanently.
4. Time the griefing so that the blocked function is time-critical — e.g. push the array right before an auction settlement, a liquidation window, or a refund deadline, so the protocol must either accept a loss or force a migration.
5. Demand a payment to "unblock" (extortion), or exploit the frozen state in a secondary market (the trapped funds become unclaimable and the position's value collapses for someone else to buy).

## False positives

- The loop is over a bounded, admin-curated array with an explicit `MAX_` constant and a `require(length <= MAX)`.
- The batch function is paginated (`start`, `limit`) and callers can process in chunks.
- The loop is over a fixed-size constant (e.g. 3 oracles, 3 chains).
- The function is `view`/off-chain only (gas cost irrelevant), or is called exclusively by the protocol with a small, protocol-controlled list.
- Each iteration is guarded with `try/catch` and failures are skipped, so one bad element cannot block the batch.

## Confirmed examples

1. **SWC-128 – DoS With Block Gas Limit** (registry): the canonical description of a storage-array loop that becomes uncallable as the array grows, with `transfer`/`send` examples inside the loop. https://swcregistry.io/docs/SWC-128
2. **SWC-113 – DoS with Failed Call** (registry): one reverting recipient in an unbounded batch kills every other claim — the "loop over external calls" variant. https://swcregistry.io/docs/SWC-113
3. **Parity multisig, 2017-11-06** (Ethereum, 514k ETH frozen): a single call into the shared library executed `selfdestruct` on it, and every multisig delegating to it had `_wallet` functions that could no longer be executed — a permanent bricking of the batch of wallets that depended on that code path. https://blog.openzeppelin.com/parity-wallet-hack-revisited-25d734b0f16d
