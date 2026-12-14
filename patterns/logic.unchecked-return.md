# logic.unchecked-return

**When to look for this:** `IERC20(token).transfer(...)` / `.transferFrom(...)` used as a statement, a low-level `call` whose `success` bool is discarded, `.send()` whose return is ignored, or a `try`-less external call whose failure is allowed to be silent.

## Shape of the bug

The protocol assumes an external call succeeded because it did not revert. Two failure classes make that false. **Token-level**: `transfer`/`transferFrom` return `bool`; USDT-like tokens return nothing (so a strict `require(ret)` reverts — a DoS), while tokens that return `false` on failure (or a malicious token deployed for the attack) let a "deposit" succeed with no tokens moved, minting shares or credit out of thin air. **Call-level**: `(bool ok, ) = target.call(data)` without `require(ok)`, or `payable(x).send(v)` without checking, so a failed transfer/notification is treated as success and accounting is advanced anyway; Solidity <0.5 `call` returns no error at all. A related shape is a *hard-coded* call to `token.transfer` on a token that is not the one the accounting uses.

## Where it lives

- ERC20-handling: vaults, staking, bridges, routers, fee collectors
- `payable(...).send()` / `.call{value:}` in withdrawals and refunds
- ERC777/ERC1155/ERC721 `safeTransferFrom` on tokens with callbacks (also `reentrancy.callback-hook`)
- Bridges: `payable(relayer).transfer(fee)` inside a loop (see `dos.griefing`)
- Any `try externalFn() returns (...) {} catch {}` with an empty catch that does not revert

## Smell list

1. `token.transfer(to, amt);` or `token.transferFrom(a, b, amt);` as a bare statement, no `require`/`if (!…) revert`.
2. `payable(to).send(amt);` with the returned `bool` unused (and `.transfer` used with a fixed 2300 gas stipend that can brick the payout).
3. `(bool ok, ) = to.call(...);` then state mutated regardless of `ok`.
4. Empty `catch {}` on a critical external call (e.g. `try token.transfer(...) {} catch {}`), swallowing the failure.
5. `token.transfer` used instead of `safeTransfer` for a token that may not return a bool (USDT) — works today, reverts or mis-reports for a new token.
6. Custom token wrappers (`_transfer`, `feeOnTransfer` hooks) called without checking their internal `require`, or return data ignored (`bool ok = token.call(...)`).
7. A `balanceOf` delta check missing after `transferFrom` (the only robust way to support both non-standard and fee-on-transfer tokens).
8. Assembly `call` whose `success` is pushed but never tested.

## Grep / search strings

```bash
rg -n --glob '*.sol' '\.transfer\(|\.transferFrom\(' | rg -v 'safeTransfer|bool |require|='
rg -n --glob '*.sol' '\.send\('
rg -n --glob '*.sol' '\(bool\s+\w+,\s*\)\s*=\s*\w+\.call'
rg -n --glob '*.sol' 'catch\s*\{\s*\}'
rg -n --glob '*.sol' 'SafeERC20|safeTransfer|safeTransferFrom|forceApprove'
rg -n --glob '*.sol' 'balanceOf\([^)]*\)\s*-\s*\w*balance|delta'
```

## Invariants to break

1. `assert(token.balanceOf(vault) >= accountedAssets)` — the contract's accounting must never exceed the tokens it truly holds (a false-returning transfer breaks this).
2. `assert(!depositSucceedsWithFailingToken)` — with a token whose `transferFrom` returns `false` and moves nothing, `deposit` must revert, not mint shares.
3. `assert(withdrawn == requested)` — a withdrawal that "succeeds" must have delivered the funds; `send`/`call` failures must revert the whole transaction.
4. `assert(sum(refunds) == totalRefundable)` after a batch payout — silence must not be treated as payment.

## Attack recipe

1. Find a deposit/repay path that trusts `transferFrom`'s failure mode. If the token is attacker-deployable (permissionless market listing, "any token" vault, a factory that accepts a token address), deploy a token whose `transferFrom` returns `false` without moving funds (or moves 1 wei).
2. Deposit → the protocol credits your full amount and mints shares / increases credit.
3. Borrow against the credited value, or withdraw real assets against the fake shares; leave the fake token as the only collateral.
4. For a payout path: find `payable(x).send(v)` in a loop or a `call` whose failure is ignored; make the recipient revert (contract with a reverting `receive`, or a gas-griefing consumer) so the protocol marks the payment as done while funds stay in the contract — then claim them again, or make the protocol's accounting insoluble.
5. For USDT-style tokens: if the code does `require(token.transfer(...))`, the protocol is bricked for that token — a griefing/DoS finding rather than theft.

## False positives

- `SafeERC20.safeTransfer/safeTransferFrom` from OpenZeppelin (handles both no-return and false-return tokens).
- The return is checked in a wrapper (`_doTransfer` with `require(ok)`), or the code uses a balance-delta measurement.
- Solidity >= 0.8 with `(bool ok, ) = ...; require(ok, ...)` — check the `require` is on the same `ok`.
- The call target is `address(this)` or a trusted immutable contract whose interface cannot fail.
- `catch` block re-reverts or records an explicit failure that compensates the user off-chain.

## Confirmed examples

1. **Pickle Finance, 2020-11-21** (Ethereum, ~$20M). The pJar `swapExactJarForJar` path trusted token transfers/return values: the attacker supplied crafted token contracts (a fake "jar"/token pair) so the swap proceeded with tokens that did not move value, draining the jar's real balance. The exploit is documented as a validation gap in the jar's token interaction rather than a compiler bug. https://rekt.news/pickle-finance-rekt
2. **SWC-104 – Unchecked Call Return Value** (registry): the canonical reference, with the `call.value(...)()` example and the `address.call` variant; also covers `bool`-returning ERC20s. https://swcregistry.io/docs/SWC-104
3. **OpenZeppelin `Address`/`SafeERC20`** — the library exists precisely because "some tokens do not return a bool" and "some return false instead of reverting"; any hand-rolled transfer is a candidate. https://docs.openzeppelin.com/contracts/4.x/api/security
