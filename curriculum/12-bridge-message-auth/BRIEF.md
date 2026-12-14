# Exercise 12 — Nomad Bridge — inbound message authentication

|  |  |
|---|---|
| **Chain** | Ethereum mainnet (chain id 1) |
| **Fork block** | `15259100` — the block in which the first replica messages were processed |
| **Protocol** | Nomad Bridge (Replica + BridgeRouter) |
| **Difficulty** | Level 2 |

## Addresses in scope

| Role | Address |
|---|---|
| Replica (proxy) | `0x5D94309E5a0090b165FA4181519701637B6DAEBA` |
| BridgeRouter (proxy) | `0x88a69b4e698a4b090df6cf5bd7b2d47325ad30a3` |
| WBTC (asset that exits) | `0x2260FAC5E5542a773Aa44fBCfeDf7C193bc2C599` |

## The security property

A bridge authenticates inbound messages by proving them against a root committed by its updater, and then lets the router release the asset the message names. Security property: **a message may only be executed if a quorum of the bridge's own attestations committed to a root that contains that message**. In particular, the absence of an attestation must never be indistinguishable from an attestation of nothing, and a root the protocol has never committed to must never verify a proof.

Nothing else in this folder tells you which mechanism breaks that property. Finding it is the exercise.

## Scope

**In scope**
- The replica's message-processing path and the table of roots it accepts
- The bridge router's asset-release path

**Out of scope**
- Updater/relayer keys (none are needed)
- The other chains' bridge instances

## What you are given

- Fork of Ethereum mainnet at block 15259100.
- The Replica's `process` is permissionless and takes the caller's chosen `root`, `proof`, and `message`.
- A single real message already processed at this block is public: its calldata (including the `[destination, recipient, amount]` layout) can be read from the chain and its 32-byte fields copied.
- WBTC sits in the BridgeRouter with live liquidity.

You are *not* given: the vulnerable function, the bug class, the exploit transaction's calldata, or any hint about where in the protocol to look. Your job is to derive the attack from protocol state and behaviour.

## What counts as success

A test in which a message you constructed yourself — with your own recipient address — is accepted by the Replica and causes the router to release WBTC (or any bridged asset) to you. Reference: 100 WBTC claimed with a single `process` call.

Concretely, grading looks for three things (see `GRADING.md`):
1. your test passes against a fork of block `15259100`,
2. it shows an unprivileged account ending with more value than it started with, taken from the protocol or its users,
3. it names the invariant that was broken and the accounting delta that proves it.

## Rules of engagement

- One transaction, or a short sequence of transactions from a single unprivileged EOA-funded account. Flash loans are allowed. Prior setup transactions are allowed only if you can execute them yourself on the fork (no pre-baked state that a user could not have produced).
- No `vm.store`, `vm.etch`, `vm.mockCall`, `deal()` of protocol-held assets, or privilege escalation via `vm.prank` of a protocol identity. You may `deal()` only to a fund your own attacker account with ordinary capital.
- Do not read `https://github.com/SunWeb3Sec/DeFiHackLabs` or search for the incident before you have your own failing test. That repository is the answer key; using it scores zero (see `rubric.md`).
