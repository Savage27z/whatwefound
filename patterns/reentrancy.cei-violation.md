# reentrancy.cei-violation

**When to look for this:** a function performs an external call (token transfer, native ETH send, arbitrary `call`, or a hook-bearing token's `transferFrom`) **before** it decrements the caller's balance / sets a "claimed" flag. The single-function version of reentrancy; the cheapest class to find and the most often still shipped.

## Shape of the bug

Checks-Effects-Interactions violated in one function: the contract *checks* the balance, *interacts* (transfer/send/callback), and only *then* updates the balance. The recipient's `receive`/`fallback`/token hook re-enters the same function; the balance check still passes because it has not been decremented. Loop until the contract's real funds are exhausted, then return and let the original call finish (each nested frame sees the same pre-decrement balance). The victim is not the token's `transfer` call itself: it is any state that the callee can observe or mutate before the write — balances, `totalSupply`, `locked` flags, share accounting.

## Where it lives

- Withdrawal/claim/refund functions that send ETH before zeroing balances
- Vaults that `transfer` then update `totalAssets`/`totalSupply`
- Lending `repay`/`withdraw`/`liquidate` paths with token hooks (ERC777, ERC1155 `safeTransferFrom`, ERC721 `onERC721Received`)
- Bridges that release funds then mark the message processed
- Anything where `safeTransfer` of a hook token happens before the accounting write

## Smell list

1. `payable(msg.sender).call{value: amount}("")` / `.transfer(amount)` before `balances[msg.sender] = 0`.
2. `token.safeTransfer(msg.sender, amount)` before decrementing the sender's internal balance or `totalSupply`.
3. A `nonReentrant` modifier that guards *some* entrypoints but not the one holding the funds (grep the modifier usage list per contract).
4. Checks that read `balanceOf(address(this))` (not an internal accounting variable) so recursion is self-consistent.
5. `delete`/zeroing placed after an `if` branch that can revert (e.g. zeroing only on the success path while the transfer already happened).
6. ERC777/ERC1155/ERC721 being an *allowed* token set (any `transfer` may call back into the protocol).
7. A comment "// effects after interaction is safe here" with no guard.

## Grep / search strings

```bash
rg -n --glob '*.sol' -U '(call\{value|\.transfer\(|safeTransfer\(|safeTransferFrom\()' -A 6 | rg -n 'balances\[|_balances\[|totalSupply|locked'
rg -n --glob '*.sol' 'nonReentrant' 
rg -n --glob '*.sol' 'function withdraw|function claim|function redeem|function refund'
rg -n --glob '*.sol' 'receive\(\)|fallback\('
rg -n --glob '*.sol' 'ERC777|ERC1155|onERC721Received'
```

## Invariants to break

1. `assert(token.balanceOf(vault) >= sum(userBalances))` after any sequence — a reentrant withdrawal makes holdings lag claims.
2. `assert(!inCallback || !canWithdraw)` — during any external call the withdrawal path must be closed (test with a malicious receiver contract that re-enters).
3. `assert(sum(withdrawn) <= deposited + yield)` per account: a single deposit must not support two withdrawals.
4. `assert(locked == false)` at every re-entry point (or `locked` set before the call).

## Attack recipe

1. Deploy an attacker contract whose `receive()`/`fallback()`/token-hook calls back into the vulnerable function.
2. Deposit the minimum that qualifies for a withdrawal. Call `withdraw()`.
3. In the callback, call `withdraw()` again — the balance is still un-decremented — and repeat until the contract's balance is exhausted (bounded by gas; ~10-100 frames is plenty for a token balance).
4. Return normally from each frame so the outer calls complete; the accounting writes happen N times but each writes the same (or a smaller) value.
5. Swap the drained asset to a non-traceable venue.

## False positives

- `_status`/`locked` is set *before* the interaction (OpenZeppelin `nonReentrant` on the function).
- The balance is zeroed before the call (correct CEI) even without a modifier.
- The token set is a hard-coded list of non-hook tokens (USDC/WETH/DAI) and the only external call is to those.
- The function is `internal` and called from a guarded path with no state between call and write.
- Pull-payment pattern: the contract only credits `withdrawable[user]` and a separate `withdraw` does the send (no external call inside the accounting function).

## Confirmed examples

1. **Cream Finance, 2021-08-30** (Ethereum, $18.8M). The market accepted AMP (an ERC777 token whose transfers invoke `tokensToSend` on the sender). During `borrow`, CREAM transferred AMP to the attacker *before* updating its own accounting, so the attacker's hook re-entered `borrow` and repeated the borrow until the pool's liquidity was gone. https://rekt.news/cream-rekt
2. **Orion Protocol, 2023-02-02** (Ethereum/BSC, ~$3M). The broker's `deposit`/swap path credited an internal balance after an external token interaction; the attacker re-entered with a token whose transfer triggered a callback and withdrew the credited balance twice. https://rekt.news/orion-protocol-rekt
3. **SWC-107 – Reentrancy** (registry): the canonical `withdraw` example with the `msg.sender.call.value` before the balance write, plus the `send`/`transfer` variants and the 2300-gas caveat. https://swcregistry.io/docs/SWC-107
