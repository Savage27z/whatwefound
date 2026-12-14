# access.signature-replay

**When to look for this:** the protocol authorises an action by asking "who signed this payload?" rather than "who is calling", and the signed payload does not uniquely identify the chain, the contract, and the occurrence.

## Shape of the bug

A signature commits to some of the action's parameters but not to all of the context in which it is used, so the same bytes are valid more than once. Concretely: (a) the digest omits `chainId` and `address(this)`, so a signature produced for the Ethereum deployment is accepted by the BSC/Polygon deployment at the same address (and by any post-fork state); (b) there is no per-signer nonce, or the nonce is incremented *after* the transfer/external call so a reentrant path can reuse it; (c) a "batch"/"relay" function loops over `(to, amount, sig)` entries and marks none of them consumed, so replaying one array element in a later transaction works; (d) `ecrecover` is called and the result compared with `msg.sender` rather than the claimed `owner`/`from`, which makes the signature a bearer token; (e) `v` is not restricted to `{27,28}` and `s` is not restricted to the lower half of the curve order, allowing a second valid encoding of the same signature that bypasses a `used[hash]` set keyed on the raw bytes.

## Where it lives

- Permit / meta-transaction entrypoints: `permit`, `executeMetaTx`, `forwarder`, `relay`, `multicall` with signatures
- Off-chain order books: `fillOrder`, `matchOrders`, `settle`, `cancelBySig`
- Bridges and relayers: message signatures (see also `bridge.message-replay`)
- Airdrops / claims with signed vouchers: `claim(amount, proof, sig)` on multiple chains
- Uniswap-V3-style `permit` on NFT positions; ERC-4494 permits
- Governance: off-chain vote signatures with snapshot blocks

## Smell list

1. `keccak256(abi.encodePacked(a, b, c))` used as the digest source — `abi.encodePacked` of dynamic types is ambiguous (two different argument tuples hash identically), and pairs (ERC-20 symbol/name) are a classic collision vector.
2. Domain separator computed once in the constructor as `keccak256(abi.encode(EIP712DOMAIN, keccak256(name), keccak256(version), block.chainid, address(this)))` but stored in an immutable/constant so it does not follow a chain split.
3. No `nonces[signer]++` before the state change; or the increment is inside an `if` that can be skipped.
4. `require(ecrecover(digest, v, r, s) == msg.sender)` — the recovered address is compared to the caller, so anyone can re-use someone else's signature by calling from that address's... (actually worse: it means the signature is not bound to `owner` at all).
5. `recovered != address(0)` check missing; `ecrecover` returns `0` on failure, so a signature that fails to recover matches when `owner == address(0)`.
6. `used[keccak256(signature)]` keyed on the signature bytes instead of on the structured digest (malleable duplicates bypass it).
7. A signed message struct without a `deadline`/`validUntil`.
8. Cross-chain: `DOMAIN_SEPARATOR` includes `chainId` but the signed struct's `orderHash` does not, and the order is fillable on every chain where the contract is deployed.
9. A `nonce` that is scoped per-market/per-token rather than per-signer, so a signature for market A can be pasted into market B.

## Grep / search strings

```bash
rg -n --glob '*.sol' 'ecrecover|ECDSA\.recover|SignatureChecker|toEthSignedMessageHash|hashTypedData'
rg -n --glob '*.sol' 'DOMAIN_SEPARATOR|_domainSeparator|EIP712Domain|block\.chainid|chainId'
rg -n --glob '*.sol' 'nonces\[' 
rg -n --glob '*.sol' 'used\[|_usedHashes|executed\[|isClaimed'
rg -n --glob '*.sol' 'abi\.encodePacked\([^)]*\)\s*\)\)' # packed digests
rg -n --glob '*.sol' 'v\s*==\s*27|v\s*==\s*28|uint8\s+v'      # malleability guard present?
rg -n --glob '*.sol' 'require\(\s*\w+\s*==\s*msg\.sender' | rg -i 'sign|recover'
```

## Invariants to break

1. `assert(replayReverts)` — replaying an identical signature payload in a second transaction must revert (nonce or digest-set must consume it).
2. `assert(chainBound)` — a signature valid on chain A must revert when submitted to the copy of the contract on chain B (test with `vm.chainId`).
3. `assert(sum(fulfilled[orderId]) <= order.amount)` after submitting the same signature from 10 distinct EOAs.
4. `assert(balances[user] >= 0)` and `assert(totalClaimed <= allocation)` after replaying a claim payload.
5. `assert(ecrecoverResult != address(0))` for every accepted signature (no zero-signer acceptance).

## Attack recipe

1. Capture or obtain one legitimate signed payload: from the mempool, from the protocol's public order book API, or by acting as a normal user once (self-signed).
2. Identify the missing binding: replay on the same chain (no nonce), on another chain (no chainId/address in domain), in another market (per-market nonce), or after a state reset (no deadline).
3. On the replay target, call the same entrypoint with the identical `(payload, v, r, s)`.
4. If the payload authorises a transfer from a victim, the "replay" is the theft; if it authorises a *claim*, replay it from N fresh addresses (each with only gas) to multiply the payout.
5. For malleability: flip `s -> n - s` and `v -> 55 - v` (EIP-2 non-canonical) and re-submit when the contract dedupes on raw signature bytes.
6. Sweep gains in one atomic transaction (flash-loan funded where capital is needed).

## False positives

- `EIP712` + `nonces[signer]++` + `block.chainid` in the domain separator + `deadline` — the four bindings are all present.
- The signature is only accepted from a trusted relayer address (`msg.sender == relayer`) *and* the relayer tracks the nonce off-chain (still note the trust assumption).
- `used` mapping keyed on the structured digest, not on the raw signature bytes.
- `ECDSA.recover` from OpenZeppelin >= 4.7 (rejects high-`s` and `v ∉ {27,28}`), plus a `nonce`.
- The "signature" is a Merkle proof and the leaf set is immutable (see `crypto.merkle-forgery`).

## Confirmed examples

1. **Anyswap v3 router, 2021-07-20** (Ethereum/BSC/Fantom, ~$8M). The v3 router's `anySwapOutUnderlyingWithPermit` path took the token, the `from` address and the permit signature as independent calldata arguments and never bound them to each other, so an attacker supplied a valid-looking permit for a victim and moved the victim's tokens; the same call pattern was re-used across the chains where the router had been deployed at the same address. Reported as signature-validation failure with cross-chain reuse. https://rekt.news/anyswap-rekt
2. **SWC-121 – Missing Protection against Signature Replay Attacks** (registry entry, with the `sendMessage`/`ecrecover` reference implementation): documents the exact shape of a relay that checks a signature but does not consume it. https://swcregistry.io/docs/SWC-121
3. **SWC-117 – Signature Malleability** (registry): `ecrecover` without `s <= secp256k1n/2` and `v ∈ {27,28}` allows a second encoding of one signature; any dedupe keyed on signature bytes is bypassed. https://swcregistry.io/docs/SWC-117
4. **EIP-712** specification requires `chainId` and `verifyingContract` in the domain separator for exactly this reason; a domain separator that omits either is replayable by construction. https://eips.ethereum.org/EIPS/eip-712
