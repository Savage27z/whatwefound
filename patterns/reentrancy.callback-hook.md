# reentrancy.callback-hook

**When to look for this:** the protocol *invites* a call back into user code and then continues with its own state — flash-loan callbacks (`onFlashLoan`, `uniswapV3FlashCallback`, `receiveFlashLoan`, `onMorphoFlashLoan`), NFT hooks (`onERC721Received`, `onERC1155Received`), ERC-777 `tokensToSend`/`tokensReceived`, native ETH `receive()` after a payout, or a "strategy"/"plugin" interface the protocol calls.

## Shape of the bug

A callback is an external call where the *callee is chosen by the attacker by construction*. The protocol either (a) states its invariants only at the end of the entrypoint (transiently violated during the callback, and someone else reads them — see `reentrancy.read-only`), (b) performs its own state writes *after* the callback (CEI in a flash-loan flow: `flashLoan` → callback → then `require(repaid)`), or (c) trusts return values / `msg.sender` identity inside the callback (a hook that reports `operator`, a flash lender that trusts the borrower's accounting). The distinguishing feature versus plain reentrancy: the entrypoint is *designed* to hand control to the attacker, so guards must be value-based (measure balances) rather than lock-based.

## Where it lives

- Flash-loan receivers and `IERC3156FlashBorrower` implementations
- Uniswap V3 `IUniswapV3FlashCallback`, Balancer `IFlashLoanRecipient`, Aave `executeOperation`
- NFT marketplaces and staking with `safeTransferFrom` + `onERC721Received` re-entering `bid`/`claim`
- ERC-777 tokens as the payout asset (Cream)
- Native ETH refunds in `refund()`/`cancel()` flows
- Proxy/plugin registries that call `plugin.hook()` with protocol authority

## Smell list

1. `flashLoan` (or any lender) that checks repayment *after* the callback by comparing `balanceOf(this)` — a callback that donates/moves the token mid-flight can satisfy it while the accounting is wrong.
2. A callback implementation (`onFlashLoan`) that does not verify `msg.sender == expectedPool` and does not verify `initiator == address(this)`.
3. NFT hook (`onERC721Received`) that is reachable while a `bid`/`claim` in the marketplace is mid-state (marketplace calls `safeTransferFrom` to the winner before finalising the auction).
4. Protocol transfers an ERC-777 token and then continues its own bookkeeping (Cream).
5. `receive()`/`fallback()` in the protocol itself that forwards to arbitrary code.
6. A `try pool.callback() {}` that ignores failure and continues as if the hook ran.
7. A `callbackGas`/`minGas` parameter configured to an attacker-chosen value (griefing the callback into reverting = DoS).
8. `plugin`/`strategy` address set from a user parameter and invoked without an allowlist (`delegatecall` variant: `access.delegatecall-injection`).

## Grep / search strings

```bash
rg -n --glob '*.sol' 'onFlashLoan|uniswapV3FlashCallback|receiveFlashLoan|executeOperation|onMorphoFlashLoan' 
rg -n --glob '*.sol' 'onERC721Received|onERC1155Received|tokensReceived|tokensToSend'
rg -n --glob '*.sol' 'function receive\(\)|function fallback\(\)'
rg -n --glob '*.sol' 'msg\.sender == .*(pool|vault|lender)' | rg -i 'flash|callback'
rg -n --glob '*.sol' 'initiator'
```

## Invariants to break

1. `assert(flashLoanRepaid(amount + fee))` measured as a *delta* of the lender's balance across the whole transaction, and `assert(lenderAccountingUnchanged)` after the callback.
2. `assert(!inAuction || bidStateIsFinal)` — during any NFT hook, the marketplace's auction state must already be final for that token.
3. `assert(sum(deposits) == balanceOf(this))` immediately after (not during) every callback.
4. `assert(msg.sender == trustedPool && initiator == address(this))` inside every callback implementation.
5. `assert(reentrancyLockHeldDuringCallback)` — a `nonReentrant` guard must be held across the callback, not released before it.

## Attack recipe

1. Find a flash-loan integration (any protocol that lends and calls back) and check whether the lender or any third party in the same transaction reads state mid-callback.
2. Write the receiver: `onFlashLoan` (or equivalent) that, inside the callback, performs the exploit action (deposit/borrow/liquidate/bid) against the target that trusts the transient state.
3. Repay the loan at the end of the callback so the lender's own check passes; the damage was done in the middle.
4. For NFT hooks: win or bid on an auction whose `safeTransferFrom` to you happens before the marketplace clears `auction.bidder`, then re-enter `claim`/`withdraw` for the same token.
5. For ERC-777: deposit the hook token, and in `tokensToSend` re-enter the lend/borrow path before the protocol's accounting settles (Cream).
6. Bundle everything in one transaction so no external actor can interfere; use a builder/private relay to avoid being front-run.

## False positives

- The callback is guarded with a `nonReentrant`-style lock that is *held* during the callback, and the supplier of funds measures balances before/after the whole operation.
- The protocol only reads its own state after the callback returns and no other contract in the transaction reads it.
- The flash loan requires the borrower to return exactly `amount + fee` measured as a balance delta (Uniswap V3 pattern), so mid-callback state cannot satisfy the check.
- The hook-bearing token is a hard-coded non-hook token.

## Confirmed examples

1. **Cream Finance, 2021-08-30** (Ethereum, $18.8M). AMP is an ERC-777: the `transfer` inside Cream's `borrow` invoked the attacker's `tokensToSend` hook, which re-entered `borrow` before Cream had finished its bookkeeping. The callback hook *is* the exploit surface. https://rekt.news/cream-rekt
2. **Sturdy Finance, 2023-06-12** (Ethereum, $800k). The Balancer `receiveFlashLoan` callback was the window in which `getRate()` of the b-stETH-STABLE pool was inconsistent; the market accepted collateral at the inflated rate. https://rekt.news/sturdy-rekt
3. **Conic Finance, 2023-07-21** (Ethereum, $4.2M). Curve's `remove_liquidity`/flash-loan callback window left `get_virtual_price()` inflated; the omnipool's price read inside that window was the exploitable step. https://rekt.news/conic-finance-rekt
