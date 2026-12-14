# Answer — Exercise 03

**`execute()` recovers and validates the owner's signature but never consumes a nonce or records the signed hash, and the signed deadline is an unguarded integer that overflows — so signatures published years ago still relay today, repeatedly.**

## Ground truth

|  |  |
|---|---|
| DeFiHackLabs PoC | `src/test/2026-10/Argent_exp.sol` |
| Fork | Ethereum mainnet, block `26225797` |
| Exploit tx | `0xbfed8d33561ed5f9cbd0f4e62a5bbd20187a64f3e22180148dcb58ed6ebaa795` |
| Verdict in this curriculum | PASS |

## Root cause

Two independent defects on the same module stack, both reachable through `execute(address,bytes,uint256,bytes,uint256,uint256)` (selector `0xaacaaf88`). (1) The relay path recovers the owner/guardian ECDSA signature over the signed message but never consumes `nonce` and never stores the signed-message hash as used, so the same 65-byte signature is accepted again and again — the attacker relays the same owner signature 19 times in one transaction, each time forcing the wallet to spend more of its own funds. (2) The signed payload's expiry is not enforced and the recovery module's deadline setter (`0x254a2e49`) takes an attacker-supplied period that wraps the deadline into the past, so a years-old guardian signature drives `executeRecovery` + `finalizeRecovery` to an immediate same-transaction owner change.

**The wrong guard / variable, named precisely.** The wrong state is `nonce` — it is passed in as a caller-supplied argument and never compared to a per-wallet counter, and no `usedSignatures[digest]` mapping exists. The wrong check is the deadline test, which compares `block.timestamp` against a signed integer with no overflow-safe arithmetic and no lower bound on the period supplied to the recovery-deadline setter.

## Call sequence

1. Read one historic relayed transaction for wallet `0xe545…8f66` (e.g. the 2021 swap relay) and copy its signature bytes and payload verbatim.
2. Flash-borrow ~0.5 WETH from Balancer so you can push the thin MARK/WETH pool around.
3. Overflow the recovery deadline via the recovery module's setter so the guardian signature from 2020 passes `executeRecovery`, then `finalizeRecovery` flips the wallet's owner to your address in the same transaction.
4. Loop 19 times: push WETH into the MARK/WETH pool, relay the *same* owner swap signature through `execute()`, which makes the wallet buy MARK at the top of your move; sell the MARK back for the WETH the wallet just paid.
5. Repay the flash loan and swap the net WETH into USDC.
6. Repeat on wallet `0x5a79…5440` without the owner change (9 iterations, 1,000 USDC spent per iteration).

## Why the existing guard misses it

The signature is genuinely the owner's, and the module does verify it. Verification answers 'did the owner authorize this message once?', but the module never records 'this message has been used'. The deadline guard looks like an expiry check but is defeated by arithmetic that is not overflow-safe and by a setter that lets a caller move the deadline backwards.

## Fix (minimal, in the protocol's own style)

Consume the authorization: persist the replay key and enforce the expiry with checked arithmetic.

```diff
 function execute(address wallet, bytes calldata data, uint256 nonce, bytes calldata signature, uint256, uint256) external {
     bytes32 digest = keccak256(abi.encode(wallet, data, nonce, ...));
     if (!_isValidSignature(wallet, digest, signature)) revert BadSignature();
+    if (usedSignatures[digest]) revert AlreadyUsed();
+    usedSignatures[digest] = true;
+    if (block.timestamp > signedDeadline) revert Expired();
     (bool ok,) = wallet.call(data);
     require(ok);
 }
// recovery-deadline setter: bound the period
+    if (period < MIN_PERIOD || period > MAX_PERIOD) revert BadPeriod();
```

## Invariant that would have caught it

> For each wallet, the number of successful relayed executions carrying a given signature digest is at most one, and no signed payload may execute after the expiry recorded inside it.

Expressed as a test, that invariant fails on block `26225797` and passes on the fixed code.

## Verified run on this machine

`forge test --contracts src/test/2026-10/Argent_exp.sol` on this machine: `[PASS]`, 3 tests passed. Logged: `5a79 leg USDC gain: 1877.419234`, `e545 leg USDC gain: 48778.499253` (combined 50,655.918487 USDC, matching the on-chain txs).

## Common wrong answers and what they miss

- **Saying the owner's key was compromised** — No key is needed; the signatures were already public on-chain for years.
- **Attacking the MARK pool** — The pool being thin is a multiplier, not the vulnerability; with a deep pool the same replay still drains the wallet.
- **Claiming `nonce` is checked but reused** — There is no per-wallet nonce state at all — the argument is decorative.
