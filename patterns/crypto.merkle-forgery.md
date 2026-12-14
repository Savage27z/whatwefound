# crypto.merkle-forgery

**When to look for this:** `MerkleProof.verify`-style code, airdrop/claim trees, rollup withdrawal trees, IAVL/ICS-23 proofs, or any "the set of allowed X is committed to a root" mechanism — and you ask whether a leaf you were never given can be proven.

## Shape of the bug

Merkle proofs are only sound if the leaf and internal-node encodings are domain-separated and the hash pair is ordered unambiguously. Recurring breaks: (a) **missing check on claimed status** — a valid proof can be submitted repeatedly (this is `logic.replay-duplicate`, but the tree makes it easy to miss); (b) **second-preimage** — `leaf = keccak256(abi.encodePacked(account, amount))` with variable-length fields (or no `0x00` leaf prefix) lets an internal node be passed as a leaf, or two different `(account, amount)` pairs produce the same 64-byte preimage; (c) **unordered pairs** — `keccak256(a, b)` without sorting lets an attacker present `(b, a)` and reach a different root when the tree was built the other way; (d) **no proof-length bound** — a 0-length proof means `leaf == root`, so if `root` is ever a claimable leaf, one leaf is provable for everyone; (e) **non-standard tree verification** (BNB Bridge's IAVL `Left`/`Right` handling accepted a proof that did not correspond to the stored value); (f) index-based claims without checking `claimed[]` before minting.

## Where it lives

- Airdrop/claim contracts (`claim(proof, amount)`)
- Rollup/bridge withdrawal trees (L2 → L1)
- IAVL / ICS-23 proof verification in Cosmos-SDK-based bridges (BNB Bridge)
- Allowlist gates (`isAllowlisted(proof)`)
- Any `verifyProof(root, leaf, proof)` re-implementation

## Smell list

1. `leaf = keccak256(abi.encodePacked(account, amount))` — no `0x00` prefix, packed dynamic types.
2. Hash pair not sorted and not prefixed with `0x01` (`keccak256(abi.encodePacked(a,b))` without ordering both sides in `verify`).
3. `require(proof.length == 0)` path accepting `leaf == root`.
4. `claim` that does not mark `claimed[account]` (or marks it after the transfer).
5. Proof verifier in `assembly` or a custom library where the fold direction depends on a `left`/`right` flag from calldata.
6. Root updatable by a single key with no timelock (a root swap makes previously unprovable leaves provable).
7. `verify` returns `true` for `proof.length > MAX_DEPTH` (unbounded loop / DoS or malleability).
8. Leaf includes `msg.sender` but the tree was built with an index, or vice versa (mismatch that lets one account claim another's leaf).

## Grep / search strings

```bash
rg -n --glob '*.sol' 'MerkleProof|verifyProof|processProof|merkleRoot|_verifyProof'
rg -n --glob '*.sol' 'keccak256\(abi\.encodePacked\(' | rg -i 'leaf|proof|account|amount'
rg -n --glob '*.sol' 'claimed\[|isClaimed'
rg -n --glob '*.sol' '0x00|0x01|\\x00|\\x01' # leaf/node domain separation
rg -n --glob '*.sol' 'function claim\(.*bytes32\[\]'
```

## Invariants to break

1. `assert(!verify(leafFabricated, proof))` for a leaf never inserted — test the second-preimage: pass an internal node as a leaf.
2. `assert(claimed[account] == false)` before every mint, and `assert(totalClaimed <= sum(rootLeaves))`.
3. `assert(proof.length <= MAX_DEPTH)` and `assert(proof.length > 0 || leaf != root)`.
4. `assert(swapPairHashesReverts)` — presenting `(b,a)` for an `(a,b)` node must not verify.

## Attack recipe

1. Get the tree structure: the root, one legitimate `(leaf, proof)` pair (from the frontend or another claimer's calldata), and the depth.
2. Try the cheap forgeries first: `proof = []` with `leaf = root`; `leaf` built as `keccak(a, b)` of two known nodes; swapped-pair presentation.
3. If the leaf encoding is unambiguous, hunt the second-preimage instead: find two `(account, amount)` tuples whose `abi.encodePacked` concatenation is identical (possible when the first field is variable-length, e.g. a string or a `bytes`).
4. Submit `claim(fabricatedLeaf, minimalProof)`; if it verifies, mint the claimed amount to your address.
5. For the recurring-claim variant, just resubmit the legitimate proof N times.

## False positives

- `MerkleProof` from OpenZeppelin (>= 4.x) with leaves built as `keccak256(abi.encode(...))` and a documented `0x00`/`0x01` or fixed-width convention, plus a `claimed` mapping.
- Proof length is bounded and `processProof` reverts on `proof.length > 32`.
- The root is immutable (set in the constructor) so no root-swap attack, and `claim` sets `claimed[msg.sender]` before the transfer.
- The tree is a sparse Merkle tree with key-based inclusion (no second-preimage risk).

## Confirmed examples

1. **BNB Bridge (BSC Token Hub), 2022-10-06** (BSC, ~$570M, ~$110M recovered). The bridge verified IAVL proofs for cross-chain withdrawals; a crafted proof exploited the verifier's handling of the proof's left/right path so that an arbitrary (attacker-chosen) value was accepted as stored under a legitimate key. The chain was halted to contain it. https://rekt.news/bnb-bridge-rekt
2. **OpenZeppelin `MerkleProof`** — the library documents the required conventions (`keccak256(abi.encodePacked(...))` leaves with sorted pairs and an explicit `0x00`/`0x01` prefix choice) and is the reference to diff any hand-rolled verifier against. https://docs.openzeppelin.com/contracts/4.x/api/utils#MerkleProof
3. **Nomad Bridge, 2022-08-01** (~$190M): a degenerate trusted root (`bytes32(0)` accepted as confirmed) made *every* unproven message provable — the extreme case of "leaf/root binding is missing". https://rekt.news/nomad-rekt
