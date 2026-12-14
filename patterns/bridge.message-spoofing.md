# bridge.message-spoofing

**When to look for this:** the destination side accepts a *claim* that a message/transfer happened on the source, and the proof of that claim is checked by code the attacker can influence — a signature set, an inclusion proof, a trusted-root variable, or a "verifier" contract address taken from storage.

## Shape of the bug

The bridge must be convinced that a message it never saw is legitimate. Recurring shapes: (a) **trusted root initialised to a value that accepts everything** — Nomad's `confirmAt[0]` was `0x0`, so any message whose "proven" leaf resolved to zero was accepted, and once one attacker found it, the mempool filled with copies; (b) **signature verification that can be satisfied with empty/forged input** — Wormhole's Solana verifier used a deprecated `secp256k1_verify` sysvar instruction whose program-id check was bypassed, so arbitrary "signatures" verified, letting the attacker mint 120k wETH; (c) **message hash not bound to the source chain / contract** so a message from a test/other deployment is accepted; (d) **a verification cache keyed on leaf only** where two leaves share a prefix (see `crypto.merkle-forgery`); (e) validation against a token/message field taken from the caller (`Qubit`: `deposit` with a null token address treated as success).

## Where it lives

- Optimistic/light-client bridges with a `roots`/`confirmedAt` mapping (Nomad family)
- Guardian/validator-signed transports (`verifySignatures`, `parseAndVerifyVM`)
- Merkle-proof bridges (Tornado-style tree, ZK rollup withdrawal trees)
- Token-bridge "handler" contracts with a `token`/`message` field supplied by the caller
- Any `require(isValid(...))` where `isValid` returns true for empty/zero input

## Smell list

1. `mapping(bytes32 => uint256) public confirmedAt;` with `confirmAt[bytes32(0)] = block.timestamp` or a root set in an initializer that can be zero.
2. `require(acceptableRoot[root])` where `acceptableRoot` is populated by a `setRoot` that accepts `0x0` (no `require(root != bytes32(0))`).
3. `verifySignatures` that checks `sigCount >= threshold` but tolerates `sigCount` computed from attacker-controlled lengths, or uses a deprecated precompile/sysvar.
4. Proof verification with `leaf == bytes32(0)` treated as "proven" (zero-proof shortcut).
5. The message digest does not include `block.chainid`/`sourceChainId`/`emitterAddress` — a message from another chain/deployment is valid here.
6. `token`/`asset` address in a deposit message is caller-supplied and only checked against a *whitelist that includes address(0)*.
7. `require(success)` on a token call whose return value is a bool that a fake token can forge.
8. Verification implemented in `assembly` with a custom hash whose padding is ambiguous.

## Grep / search strings

```bash
rg -n --glob '*.sol' 'confirmedAt|acceptableRoot|setRoot|trustedRoot|provenRoot'
rg -n --glob '*.sol' 'verifySignatures|parseAndVerifyVM|sigCount|threshold'
rg -n --glob '*.sol' 'bytes32\(0\)\s*==|==\s*bytes32\(0\)|root\s*!=\s*bytes32\(0\)'
rg -n --glob '*.sol' 'emitMessage|messageHash|leaf|proof'
rg -n --glob '*.sol' 'secp256k1|ecrecover' 
```

## Invariants to break

1. `assert(!acceptableRoot(bytes32(0)))` — the zero root must never be acceptable.
2. `assert(proofValidOnlyForKnownMessage)` — a message never emitted on the source chain cannot be proven on the destination.
3. `assert(digest` includes chainId, emitter, nonce`)` — a message emitted on chain A must not verify on chain B.
4. `assert(replaying a zero-filled proof reverts)`.

## Attack recipe

1. Read the destination contract's trusted-root/verifier state. Check whether `root == 0` or `confirmedAt[0] != 0` is acceptable — that alone proves universal forgery.
2. Craft a message with the fields you want (recipient = you, amount = pool balance) and a proof that resolves to the accepted (zero) value.
3. Submit `process(message, proof)`; the verification passes because the "proven" value equals the accepted root.
4. Repeat, or copy any other attacker's calldata and re-target it to your address (the Nomad mempool free-for-all), or batch multiple messages in one transaction.
5. Bridge the minted wrapped asset out and unwrap/sell it before the pause.

## False positives

- The root is set only via a two-step optimistic mechanism (`proposed` root + challenge period) and `0x0` is explicitly rejected.
- Signature verification uses a current, audited library (e.g. `secp256k1` in-program verification) with the program id pinned, and the guardian set rotation is timelocked.
- The proof is verified by a ZK verifier contract with a fixed verifying key (then the risk moves to `crypto.zk-verifier-bug`).
- Messages are bound to `(chainId, emitter, nonce)` and the emitter is `onlyRemoteBridge`.

## Confirmed examples

1. **Nomad Bridge, 2022-08-01** (Ethereum, ~$190M). After a routine upgrade, the `Replica` contract's `confirmAt` mapping had `confirmAt[bytes32(0)] = 1` set by the initializer path, and `process()` accepted any message whose `_message.prove()` returned the zero hash. Because the proof for an arbitrary message could be made to have a zero intermediate, anyone could (and hundreds did) copy the calldata and redirect the transfer to their own address. https://rekt.news/nomad-rekt
2. **Wormhole, 2022-02-02** (Solana/Ethereum, $326M). The Solana `verify_signatures` implementation passed a deprecated `secp256k1_verify` sysvar instruction without validating its program id; the attacker supplied crafted instruction data, the "signature verification" succeeded, and 120k wETH was minted against a VAA that was never signed by the guardians. https://rekt.news/wormhole-rekt
3. **Qubit Finance, 2022-01-27** (BSC, $80M). `QBridge`'s `deposit` accepted a token address the attacker controlled and treated the (failed/vacuous) transfer as a valid deposit, so `_mint` released qXETH against nothing — the message's asset field was not bound to a real, transferred asset. https://rekt.news/qubit-rekt
