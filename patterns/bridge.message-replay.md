# bridge.message-replay

**When to look for this:** a bridge/relayer executes a message or proof on the destination chain, and the code does not maintain a *consumed* set keyed on (sourceChain, messageId/depositNonce) that is written **before** the payout.

## Shape of the bug

The destination side is an idempotency problem: a message must execute exactly once. Failure modes: (a) no `processed[messageId]` flag at all, so the same proof can be submitted repeatedly (each submission releases funds or mints wrapped assets); (b) the flag is written *after* the payout, so a reentrant receiver replays before the write; (c) the id is derived from content the sender can vary (amount, recipient) rather than a monotonic nonce, so two "different" ids describe the same transfer; (d) the id space is per-chain but the verifier is shared, so a message accepted on chain A is also valid on chain B's deployment of the same contract; (e) the consumed set is stored in upgradeable storage that a proxy upgrade (or an uninitialised implementation, see `access.unprotected-init`) resets; (f) an "anyone can call `execute`" design where the *relayer* is expected to dedupe off-chain.

## Where it lives

- Lock-and-mint bridges: `executeMessage`, `receiveMessage`, `claim`, `release`, `mint`
- Message-passing transports (LayerZero `lzReceive`, Axelar `execute`, Wormhole `completeTransfer`, CCTP `receiveMessage`)
- Any `verify(proof)` + `execute()` pair split across two functions
- Governance bridges (`executeProposal` from a remote governor)
- Token bridges where the destination mints a wrapped asset per message

## Smell list

1. `executeMessage`/`receiveMessage` with no `mapping(bytes32 => bool) processed` (or equivalent `nonce >= lastNonce`).
2. The `processed[id] = true` write placed after `mint`/`transfer`/an external call.
3. Message id computed as `keccak256(abi.encode(payload))` where `payload` does not include a unique, sender-controlled nonce.
4. Nonce validation as `require(nonce >= lastNonce)` (allowing skips) or `require(nonce == lastNonce + 1)` where a *reorg/replay* can resubmit, with no per-id set.
5. `lzReceive`/`execute` without `onlyEndpoint`/`onlyRelayer` so anyone can call it with a copied payload (a replay is then free of verification too).
6. Consumed-set stored in a contract that can be upgraded, or in `storage` of a non-initialised implementation.
7. The source side allows the same `depositNonce` to be used twice (mint-side mint per nonce not enforced), so the destination sees two distinct messages for one deposit.
8. Finality assumptions: the destination releases funds on a source-chain "confirmation" that can be reorged, then the same deposit is replayed after the reorg (also `bridge.finality-assumption`).

## Grep / search strings

```bash
rg -n --glob '*.sol' 'executeMessage|receiveMessage|lzReceive|completeTransfer|receiveMessage\(|executeProposal|claim\('
rg -n --glob '*.sol' 'processed\[|executed\[|consumed\[|nonces\[|lastNonce|depositNonce'
rg -n --glob '*.sol' 'onlyEndpoint|onlyRelayer|trustedRemote|endpoint'
rg -n --glob '*.sol' 'keccak256\(abi\.encode' | rg -i 'message|payload|proof|nonce'
rg -n --glob '*.sol' 'nonce\s*>=|nonce\s*==\s*\w+\s*\+\s*1'
```

## Invariants to break

1. `assert(mintedOnDest(msgId) executes at most once)` — submitting the identical proof N times must mint once (test with a fuzz loop over the same calldata).
2. `assert(destBalanceOf(wrapped) == sum(sourceDeposits))` after replaying every message twice.
3. `assert(processed[id])` is true *before* any external call in the execution path (state ordering invariant; assert by re-entering the executor from the payout receiver).
4. `assert(msg.lzReceive only from endpoint)` — direct calls revert.
5. `assert(nonceMonotonic)` — no gap/skip that leaves a message unconsumed-but-executable later.

## Attack recipe

1. Watch the source chain for a legitimate `deposit`/`send` transaction; capture its payload/proof from the relayer's public calldata (or from the destination mempool).
2. Re-submit the identical payload on the destination. If there is no `processed` flag, the mint/release executes again.
3. If the payload is bound to a relayer, call `execute` directly (many transports allow anyone to deliver a verified message).
4. Repeat N times within the gas budget, or on every other chain where the same verifier contract is deployed with the same domain.
5. Bridge the minted wrapped asset to a DEX and exit; the bridge's backing is now over-issued and the shortfall is socialised to other users.

## False positives

- `processed[messageId]` is set before effects and keyed on a sender-generated nonce (standard practice; e.g. LayerZero's `_lzReceive` with a stored `nextNonce` per path, or Wormhole's `completedTransfers` mapping keyed on `keccak256(digest)`).
- The transport guarantees exactly-once delivery and the bridge trusts the transport's nonce (then the risk moves to `bridge.message-spoofing` / validator compromise).
- The message is idempotent by construction (a "set oracle price to X" that re-set to the same X), so replay has no economic effect.
- The destination requires a submission fee that exceeds the value released (economically non-replayable, still note it).

## Confirmed examples

1. **Wormhole `completeTransfer` → `completedTransfers[hash]`** (design reference): the guardian-signed VAA hash is marked consumed *before* minting, which is exactly the guard whose absence defines this class. https://wormhole.com/docs/protocol/infrastructure/vaas/
2. **LayerZero `_lzReceive`/`nextNonce`** (design reference): message ordering and replay protection are per (srcChainId, sender, receiver) path; a bridge that reimplements delivery without the nonce is replayable. https://docs.layerzero.network/
3. **SWC-121 – Missing Protection against Signature Replay Attacks** (registry): the same "check but do not consume" defect, applied to signed messages rather than Merkle proofs. https://swcregistry.io/docs/SWC-121

*Note: I could not verify a specific mainnet incident whose published root cause is unambiguously "bridge message replayed twice" (bridge post-mortems in 2022-2025 that look like replays are usually attributed to validator key compromise or signature verification, see `bridge.message-spoofing`). The references above are verified documentation of the correct guard.*
