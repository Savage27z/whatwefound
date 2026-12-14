# Answer — Exercise 02

**The proxy sets a transient-storage 'initializable' flag in its constructor; EIP-1153 transient storage lives for the whole transaction, so a second `initializeAccount()` call with an attacker-chosen bootstrap still passes the gate and delegatecalls into the attacker's code.**

## Ground truth

|  |  |
|---|---|
| DeFiHackLabs PoC | `src/test/2026-09/Startale_exp.sol` |
| Fork | Ethereum mainnet, block `25987505` |
| Exploit tx | `0x1a021a27c8db5ecd6428a567cedf008872f205c55e590d4dcd2ea10e31a036a2` |
| Verdict in this curriculum | PASS |

## Root cause

`AccountProxy`'s constructor calls `Initializable.setInitializable()` (a `tstore` of 1 into `INIT_SLOT`) and then `upgradeToAndCall(impl, initializeAccount(initData))`. The intent, per the source comment, is that the flag is only true during construction. `StartaleSmartAccount.initializeAccount(bytes)` guards external callers with nothing but `Initializable.requireInitializable()` — i.e. `tload(INIT_SLOT) == 1` — and then does `bootstrap.delegatecall(bootstrapCall)` with a caller-supplied bootstrap. There is no persistent `initialized` flag. Because transient storage is scoped to the transaction, not to the constructor's call frame, the `tstore` done by the proxy constructor survives the `CREATE` returning.

**The wrong guard / variable, named precisely.** The wrong variable is `INIT_SLOT` itself: a transient (`tstore`/`tload`) flag used as the account's only initialization guard. The correct guard is persistent storage — `initialized == true` written by the first successful call — plus (optionally) `msg.sender == factory`.

## Call sequence

1. In one transaction, have the factory deploy + initialize a counterfactual account (this is what real users do, and their funds are already at that address). The proxy constructor `tstore`s `INIT_SLOT = 1`.
2. Still in the same transaction, call `account.initializeAccount(abi.encode(attackerBootstrap, attackerCalldata))` on that same account from your own contract.
3. `requireInitializable()` reads `tload(INIT_SLOT) == 1` — still true, because the flag is transaction-scoped — so the call proceeds.
4. The account `delegatecall`s your `bootstrapCall` in its own context, giving your code the account's storage, its token approvals, and `address(this) == the account`.
5. Your bootstrap transfers the account's token balance to the collector address.

## Why the existing guard misses it

Every guard is present and looks right: there is a flag, it is set by the constructor, and `requireInitializable()` checks it. The bug is the *storage class* of the flag. Transient storage was chosen deliberately (cheaper, and 'only during construction'), but its lifetime is the transaction, which is strictly larger than the constructor's frame. Any call reachable later in the same transaction sees the flag still set.

## Fix (minimal, in the protocol's own style)

Make initialization idempotent with persistent state, and do not rely on constructor-scoped flags.

```diff
 contract StartaleSmartAccount {
+    bool private _initialized;
     function initializeAccount(bytes calldata initData) external {
         if (msg.sender != address(this)) {
-            Initializable.requireInitializable();
+            if (_initialized) revert AlreadyInitialized();
+            _initialized = true;
         }
         (address bootstrap, bytes memory call) = abi.decode(initData, (address, bytes));
         bootstrap.delegatecall(call);
     }
```

## Invariant that would have caught it

> For every account address, at most one `initialized` transition may ever be observed on-chain, and after the transaction that created the account, `initializeAccount` must revert for every caller.

Expressed as a test, that invariant fails on block `25987505` and passes on the fixed code.

## Verified run on this machine

`forge test --contracts src/test/2026-09/Startale_exp.sol` on this machine: `[PASS] testExploit()`, 1 passed. The test's own logs: `Attacker Before exploit USDC Balance: 0.000000`, `USDC drained from 3 reconstructed victims: 32.555561`, `Attacker After exploit USDC Balance: 32.555561`.

## Common wrong answers and what they miss

- **Exploiting the ECDSA validator by forging a signature** — The validator verifies owner signatures correctly; no signature is involved in the bug.
- **Re-initializing a *different* implementation via `upgradeToAndCall`** — The proxy's upgrade path is owner-gated via the account's own authorization; the reachable flaw is the second `initializeAccount` in the creation transaction.
- **Calling `initializeAccount` in a later transaction** — Reverts: the transient flag is gone. The exploit only exists inside the creation transaction.
