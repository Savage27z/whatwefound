# Answer — Exercise 12

**The Replica initialises its `confirmAt` table with the zero root already confirmed, so a message whose proof is against root 0x0 authenticates trivially — and every real message's calldata can be replayed with the recipient swapped.**

## Ground truth

|  |  |
|---|---|
| DeFiHackLabs PoC | `src/test/2022-08/NomadBridge_exp.sol` |
| Fork | Ethereum mainnet, block `15259100` |
| Exploit tx | `0xa5fe9d044e4f3e5aa5bc4c0709333cd2190cba0f4e7f16bcf73f49f83e4a5460` |
| Verdict in this curriculum | PASS |

## Root cause

`Replica.initialize()` writes `confirmAt[bytes32(0)] = 1`, i.e. it pre-confirms the *zero* root on the theory that an empty root is harmless. `process()` accepts a message when `acceptableRoot(root)` is true, and `acceptableRoot` consults `confirmAt[root]`. A caller can therefore supply `root = bytes32(0)` with an empty proof, and the 'authenticity' check passes for any message. The message body itself is attacker-controlled (`destinationAndNonce`, `recipient`, `amount`), so the attacker takes a real past message's calldata and replaces the recipient with their own address.

**The wrong guard / variable, named precisely.** The wrong value is the sentinel `confirmAt[bytes32(0)] = 1` in the Replica's initialization, combined with `acceptableRoot` treating a zero root as a valid attestation. The missing checks are `root != bytes32(0)` and a requirement that the root was committed by an updater *after* the message's own timestamp.

## Call sequence

1. Read a real, previously processed message from the replica (its `destinationAndNonce`, `recipient`, `amount` fields).
2. Rebuild the message with your own address as the recipient, keeping the rest of the 32-byte layout intact.
3. Call `Replica.process(leaf, bytes32(0), emptyProof, index, destinationAndNonce, committedRoot = bytes32(0), message)`.
4. `acceptableRoot(bytes32(0))` returns true because of the pre-confirmed zero root; the proof check passes trivially.
5. The Replica marks the message processed and calls the BridgeRouter, which releases 100 WBTC to your address.

## Why the existing guard misses it

The check is structurally correct — it does look up the root in a table, and it does verify the Merkle proof against that root. The table simply contains an entry nobody intended to be usable, and an empty proof is a valid proof for the empty tree. The authentication destroys itself at the point where 'no attestation' and 'attestation of nothing' are represented by the same 32 bytes.

## Fix (minimal, in the protocol's own style)

Never confirm the zero root; require a root committed by an updater and a message newer than that root.

```diff
 function initialize(...) external initializer {
-    confirmAt[bytes32(0)] = 1;
+    // no zero-root bootstrap
     ...
 }
 function acceptableRoot(bytes32 _root) public view returns (bool) {
+    if (_root == bytes32(0)) return false;
     uint256 _time = confirmAt[_root];
     if (_time == 0) return false;
     return block.timestamp >= _time + optimisticSeconds;
 }
```

## Invariant that would have caught it

> A message is executable only if there exists a committed root R != 0, committed before the fraud window elapsed, such that the message is a member of the tree with root R.

Expressed as a test, that invariant fails on block `15259100` and passes on the fixed code.

## Verified run on this machine

`forge test --contracts src/test/2022-08/NomadBridge_exp.sol` on this machine: `[PASS] testExploit()` with logs `Attacker WBTC Balance: 0.00000000` → `Attacker WBTC Balance: 100.00000000`.

## Common wrong answers and what they miss

- **"Attacker stole an updater's private key"** — No key is used; `process` is permissionless and the proof is empty.
- **"The bridge's Merkle proof verification is broken"** — It is implemented correctly; it is being asked to verify against a root that should not be acceptable.
- **"Replay of a real message to a new chain"** — The replay is finished by importing a message with an attacker recipient — the replay is only the vector, the authentication gap is the cause.
