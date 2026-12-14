# Wallet / Infra

Covers smart accounts and multisigs (Safe shape), ERC-4337 accounts/paymasters/session keys,
custody and key management, front-end and DNS integrity, RPC/relayer trust, and supply-chain
surfaces (npm, CI, deploy keys). The defining property: **the security boundary is a signing
key, an approval, or a build**, so the "vulnerability" often lives outside the audited
contract. Audit the *authorisation logic* and state the *operational* boundary explicitly.

## Threat model

| Actor | Capital | Txs | Goal |
|---|---|---|---|
| Signature forger | gas | 1 | Bypass threshold/recovery: duplicate owner signatures, malleable ECDSA, a module that executes without the threshold |
| AA bundler/paymaster abuser | gas | 1 | Get sponsored gas for arbitrary calls: paymaster validates only `sender`, not `callData`; session key without a target allowlist |
| Approval phisher | a domain or a malicious dapp | 1 | Get an `approve`/`setApprovalForAll`/`permit` signed under a benign-looking prompt, then drain |
| Key-recovery attacker | computation | many | Recover a private key from a weakly generated vanity address (Profanity), a leaked seed (Sentry/logs), or a reused nonce |
| Supply-chain attacker | an npm dep / DNS record | 0 (async) | Ship a malicious front-end or dependency that requests approvals |
| Insider/ops | role | 1 | Change a signer set, an implementation, or a guard without the documented ceremony |

The honest scoping line, and the one that wins or loses triage: **"the user's key was
compromised" is not a protocol bug.** It becomes one when the protocol makes compromise
catastrophic (single-key admin over all funds, no timelock, unlimited allowance).

Sources: https://github.com/transmissions11/solcurity ; https://github.com/Consensys/smart-contract-best-practices

## Asset flow map

```
key(s) --sign--> userOp / execTransaction --> account (Safe/proxy/4337)
                   |                              |
                   |                              |-- threshold check (checkNSignatures / validateUserOp)
                   |                              |-- modules & guards (execute WITHOUT threshold if enabled)
                   |                              |-- delegatecall (proxy upgrade / module call)
                   v                              v
              paymaster (sponsors gas) ------> target contracts (approve, transfer, swap)
                                                   |
                                    relayer/RPC/front-end (the actual UI trust boundary)
```

Three thin points:
1. **Modules and guards are more powerful than owners.** A Safe with an enabled module can be
   drained by that module without any owner signature; a guard vetoes. Audit
   `enableModule`/`setGuard` for threshold + timelock, and enumerate every enabled module.
2. **`delegatecall` in an account executes in the account's storage.** Any user-controlled
   target for `delegatecall` is an instant full takeover (`access.delegatecall-injection`).
3. **The paymaster's validation function is the authorisation for someone else's money.**
   It must check *what* is being called, not only *who* is calling.

## The 12 questions that find most criticals here

1. **Can the threshold be bypassed with duplicate signatures?** Safe's `checkNSignatures`
   historically allowed the same owner's signature twice if `ownerIndex` was not strictly
   increasing — check for `require(currentOwner > lastOwner)` in the loop. A 2-of-3 that
   accepts `[sigA, sigA]` is a 1-of-3.
2. **Can `execTransaction` be called by a non-owner?** It must be either
   `msg.sender == address(this)` (module path) or a valid threshold of signatures over the
   Safe tx hash *including* `safeTxGas`, `baseGas`, `gasPrice`, `gasToken`, `refundReceiver`,
   `nonce`, and the chain id.
3. **Is `ecrecover` output checked for zero and for malleability?** `s > secp256k1n/2` must
   revert, and `v ∈ {27,28}`; otherwise a signature is replayable in a modified form
   (`crypto.ecdsa-malleability`), which matters when the signature is hashed into a replay id.
4. **Does the 4337 `userOpHash` bind `entryPoint`, `chainId`, and `paymasterAndData`?** If the
   `entryPoint` is an `immutable` set at deploy but the account also exposes a
   `validateUserOp` callable by anyone, an attacker can deploy a fake EntryPoint and get a
   signature validated for an arbitrary call.
5. **Does the paymaster check `userOp.callData` (target + selector + amount), not just
   `sender`?** A paymaster that sponsors "any call from an allowlisted account" is a gas-drain
   for arbitrary swaps; a session key that is not scoped to `(target, selector, valueCap,
   expiry)` is a full account key.
6. **Is there a reentrancy or nonce race in `execTransaction`?** Nonce increments after the
   call (should be before), and `execTransaction` re-entered via a target callback re-executes
   from the same nonce.
7. **Can a module or guard be added without the threshold *and* a delay?** `enableModule`,
   `setGuard`, `changeThreshold`, `addOwnerWithThreshold` — each is a permanent takeover path
   if an attacker can reach it, and each is a critical if the "signature" can be a
   `delegatecall` to an attacker contract.
8. **Is there any `delegatecall` to a user-supplied address?** `execute(target, value, data,
   operation)` with `operation = DelegateCall` reachable by a non-owner, or by a module whose
   own `execute` lacks an owner check, gives full storage control including `owners[]`.
9. **Are signers contracts that can be upgraded or that depend on a single key?** A signer
   that is an EOA in a cloud KMS, or a proxy whose admin is one person, reduces the effective
   threshold. Write the *effective* threshold: "3-of-5 nominal, 1-of-5 effective".
10. **What does the front-end do with approvals?** Does the dapp ever request
    `type(uint256).max` allowances (then the loss from a UI compromise is unbounded)? Is there
    a canonical, signed, pinned front-end with SRI and DNS monitoring?
11. **Is seed/secret handling in a mobile/desktop wallet logged or transmitted?** A wallet SDK
    that sends mnemonics or keys to an analytics endpoint (Sentry/Bugsnag) is the Slope bug;
    check every `analytics`/`logger` call path that takes a `Mnemonic`/`Keypair`.
12. **Are addresses generated with weak randomness?** Vanity-address generators (Profanity
    style) use a 32-bit-ish seed; a key recovered from a vanity address is a static, decades-long
    exposure. Check how signer addresses were generated, not just how keys are stored.

Sources: https://eips.ethereum.org/EIPS/eip-4337 ; https://docs.safe.global/ (Safe modules/guards)

## Invariant catalogue

```solidity
// I1 — no execution without threshold, except the self-call module path
assert(msg.sender == address(this) || signatureCount >= threshold);
assert(uniqueOwners(signatures) && strictlyIncreasing(signatures));

// I2 — nonce strictly increases per execution (write before external call)
assert(nonce_after == nonce_before + 1 && nonceWrittenBefore(targetCall));

// I3 — modules cannot be added by anything less than threshold + timelock
assert(!canEnableModule(nonOwner) && moduleEnabledAt + delay <= now);

// I4 — no storage-changing call executes with attacker-controlled code
assert(!(operation == DelegateCall && !isTrusted(target)));

// I5 — an AA signature is bound to the canonical entry point and chain
assert(userOpHash == hash(chainid, entryPoint, sender, nonce, callData, ...));

// I6 — session keys are bounded
assert(key.expiry > now && key.targets.contains(call.to) && key.selectors.contains(call.sel) && call.value <= key.cap);

// I7 — no secret material leaves the device
assert(!logs(mnemonic) && !sends(seedToRemote) && !persists(privateKeyUnencrypted));
```

I1's `strictlyIncreasing(signatures)` is the single line that catches the duplicate-signature
class; check the actual loop indices, not the docs.

## Known-loss table

| Bug class | Typical loss | Examples |
|---|---|---|
| Multisig key compromise (validator/ops) | bridge/treasury TVL, $100M–$600M | **Ronin** 2022-03, ~$624M (5/9 keys); **Harmony Horizon** 2022-06, ~$100M (2/5) |
| Weak vanity-address key generation | treasury, $160M | **Wintermute** 2022-09, ~$160M (Profanity-generated address) |
| Seed/secret leakage from a wallet SDK | affected wallets, $8M | **Slope wallet** 2022-08, ~$8M (mnemonics sent to Sentry) |
| Front-end/DNS + approval phishing | unbounded allowances, $130M | **BadgerDAO** 2021-12, ~$130M (injected `approve` to attacker) |
| Desktop/mobile wallet key theft (malicious update, clipboard) | wallet clusters | **Atomic Wallet** 2023-06, ~$100M |

Sources: https://rekt.news/leaderboard/ ; https://github.com/SunWeb3Sec/DeFiHackLabs

## Where reviewers waste time

- **"Admin is an EOA"** — a trust statement. Convert to impact: "the EOA can call `setFee` to
  100% and drain the fee buffer in one tx with no timelock" is a finding; "is an EOA" is not.
- **Session-key expiry *values*** — the bug is a key with no expiry or an unscoped selector,
  not whether expiry is 1 day or 7 days.
- **Gas sponsorship economics** — abuse that only wastes paymaster ETH at a bounded rate is
  Medium; abuse that lets the attacker move *user* funds is Critical.
- **`ecdsa` library internals** — check the malleability guard exists; do not re-derive the
  curve.
- **Re-auditing `Safe`/`EntryPoint` core** — audited; audit the *integration* (guard, module,
  paymaster) and the storage layout of the proxy.
- **UI text and prompt wording** — only matters if signing is blind (`eth_sign` over
  unstructured data) or if the message digest does not include the display fields.

## Reportability test

**Critical**: an unprivileged address authorises a transfer it should not (module add,
delegatecall, threshold bypass), or a signer's key material is recoverable/predictable from
data the protocol publishes.

**High**: paymaster/session-key scope gaps that spend the sponsor's funds without limit but do
not move user assets; a front-end compromise path with evidence (dependency pinning, DNS
monitoring absent) — usually reported as an operational finding, not on-chain.

**Medium**: bounded gas griefing; missing malleability check with no replay consequence.

**QA/out-of-scope**: "the user approved a malicious contract" unless the protocol's own UI
requested it; "the server could be compromised" without a concrete trust boundary.

**Rejected as "user error"**: the standard Badger rebuttal — the user signed what the
protocol's front-end displayed; the root cause is the compromised delivery channel, which is
the protocol's responsibility when it is the only documented entry point. Say that, and add
the allowance-scope fix (`exact` approvals, `increaseAllowance` per action).

Sources: https://immunefi.com/immunefi-vulnerability-severity-classification-system-v2-3/ ; https://docs.code4rena.com/awarding/judging-criteria/severity-categorization
