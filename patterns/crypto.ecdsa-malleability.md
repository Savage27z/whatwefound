# crypto.ecdsa-malleability

**When to look for this:** the code calls `ecrecover` directly, accepts `(v, r, s)` from calldata, and uses the *signature bytes* (or a hash of them) as a unique identifier — a nonce, a "used" key, a claim id, a transaction id.

## Shape of the bug

For any valid ECDSA signature `(r, s, v)` over message `m`, the tuple `(r, n - s, 55 - v)` is also valid (secp256k1 order `n`). Ethereum's `ecrecover` precompile accepts **both** encodings; it returns the same address for each. A contract that dedupes on `keccak256(abi.encodePacked(r, s, v))`, or stores the raw signature as an order id, therefore believes the second encoding is a *different* authorisation: the same signature can be replayed once with `s` and once with `n - s`. The same malleability breaks "cancel by signature hash" logic and any off-chain system that derives a transaction id from the signature bytes (the historical Bitcoin malleability problem). Related defects in the same code path: `v ∈ {0,1}` accepted without normalisation, `s == 0` accepted, and `ecrecover` returning `address(0)` for malformed input being compared against an unset `owner`.

## Where it lives

- `permit`/`metaTx` helpers that do not use OpenZeppelin `ECDSA`
- Order books: `orderHash = keccak256(signatureBytes)` or `usedSigs[sig]`
- Claim/airdrop signatures where the "already claimed" flag is keyed on the signature
- Any Solidity < 0.5 code (no `--evm-version constantinople` low-s enforcement)
- Off-chain relayer accounting that derives tx ids from signatures

## Smell list

1. `ecrecover(digest, v, r, s)` without `require(uint256(s) <= 0x7FFF…A0)` (secp256k1n/2) and without `v == 27 || v == 28`.
2. `require(recovered != address(0))` missing (malformed input returns 0, which matches an unset owner).
3. `used[keccak256(signature)]` / `orderId = keccak256(abi.encodePacked(r,s,v))` — dedupe keyed on raw bytes.
4. `v` read as `uint8` from calldata and used directly, accepting 0/1 or 29/30.
5. Signature used as a mapping key for "cancelled"/"filled".
6. `ecrecover` result compared to `msg.sender` instead of the expected signer (see `access.signature-replay`).
7. `abi.encodePacked` used to build the digest with dynamic types (also a hash-collision risk).

## Grep / search strings

```bash
rg -n --glob '*.sol' 'ecrecover\('
rg -n --glob '*.sol' 'secp256k1n|0x7FFF|n/2|halfN' 
rg -n --glob '*.sol' 'v\s*==\s*27|v\s*!=\s*27|uint8\s+v'
rg -n --glob '*.sol' 'keccak256\(abi\.encodePacked\(r'
rg -n --glob '*.sol' 'ECDSA\.recover|tryRecover|toEthSignedMessageHash'
```

## Invariants to break

1. `assert(replayWithMalleatedSig reverts)` — after submitting `(r,s,v)`, submitting `(r, n-s, 55-v)` must revert (a used-set keyed on the *digest+signer* passes, one keyed on signature bytes fails).
2. `assert(recovered != address(0))` for every accepted signature.
3. `assert(claimedTotal <= allocation)` after ten malleated submissions of one signature.
4. `assert(v ∈ {27,28} && s <= secp256k1n/2)` for every accepted signature.

## Attack recipe

1. Obtain one valid signature (your own, or a victim's from the mempool/public order book).
2. Submit it normally so the protocol marks `used[sig]`.
3. Compute the malleated twin: `s' = secp256k1n - s`, `v' = 55 - v` (for `v ∈ {27,28}`).
4. Submit the twin — it recovers the same signer and, if the dedupe is keyed on bytes, passes as a new authorisation.
5. Loop with a helper that alternates the two encodings, or combine with `access.signature-replay` for unlimited reuse (each encoding works once per nonce-less path).

## False positives

- `ECDSA.recover`/`tryRecover` from OpenZeppelin (>= 4.7) — rejects high-`s` and non-canonical `v` by construction, and returns `address(0)` only on failure with an explicit `InvalidSignature` error.
- The dedupe key is `keccak256(abi.encode(digest, signer))` or a nonce, not the raw signature.
- The signature is verified by a precompile/library that enforces low-s (e.g. `ecrecover` wrapped with the check in the same function).
- The chain enforces EIP-2 at the transaction level *and* the code never uses `ecrecover` (e.g. EIP-1271 `isValidSignature`).

## Confirmed examples

1. **SWC-117 – Signature Malleability** (registry): documents the exact `(r, n-s, 55-v)` transformation against `ecrecover` and the reference implementation without the low-`s` check. https://swcregistry.io/docs/SWC-117
2. **EIP-2 (Homestead)** — mandates `s <= secp256k1n/2` for *transactions*; contract-level `ecrecover` is not covered by this rule, which is why libraries must enforce it. https://eips.ethereum.org/EIPS/eip-2
3. **OpenZeppelin `ECDSA`** — the library's `tryRecover` rejects `s > secp256k1n/2` and `v ∉ {27,28}`; its documentation states the malleability risk explicitly. https://docs.openzeppelin.com/contracts/4.x/api/utils#ECDSA

*Note: I could not verify a named mainnet DeFi incident whose published root cause is exclusively ECDSA malleability (the historical instance is Bitcoin's transaction-ID malleability affecting Mt.Gox, which is off-chain and outside the taxonomy's chain set). The three references above are verified specifications/libraries.*
