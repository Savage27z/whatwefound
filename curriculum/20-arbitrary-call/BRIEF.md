# Exercise 20 — SushiSwap RouteProcessor2 — executing a route

|  |  |
|---|---|
| **Chain** | Ethereum mainnet (chain id 1) |
| **Fork block** | `17007841` — parent of the exploit block 17007842 |
| **Protocol** | SushiSwap RouteProcessor2 |
| **Difficulty** | Level 2 |

## Addresses in scope

| Role | Address |
|---|---|
| RouteProcessor2 (vulnerable) | `0x044b75f554b886A065b9567891e45c79542d7357` |
| Victim with a standing approval | `0x31d3243CfB54B34Fc9C73e1CB1137124bD6B13E1` |
| WETH | `0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2` |

## The security property

A swap router executes a caller-supplied route and moves only the caller's own funds. Security property: **the router may only transfer tokens for which the caller supplied the input in the same call, and may only call contracts whose behaviour it can predict**. No field of a user-supplied route may cause the router to (a) `call` an attacker contract, or (b) `transferFrom` an address other than the caller.

Nothing else in this folder tells you which mechanism breaks that property. Finding it is the exercise.

## Scope

**In scope**
- The router's route execution and the callbacks it exposes
- The route encoding: which fields the router trusts, and which it validates

**Out of scope**
- The pools themselves (no liquidity is harmed)
- SushiSwap governance

## What you are given

- Fork of Ethereum mainnet at block 17007841.
- A real victim (0x31d3243C…) holds a large standing approval to RouteProcessor2 — a leftover from prior legitimate swaps.
- The route is a byte string the caller constructs: `[command][token][num][share][poolType][pool address][zeroForOne][recipient…]`.
- The router exposes the callbacks its swap path uses; their decoding logic is in the verified source.

You are *not* given: the vulnerable function, the bug class, the exploit transaction's calldata, or any hint about where in the protocol to look. Your job is to derive the attack from protocol state and behaviour.

## What counts as success

A test where a single call to `processRoute` results in WETH (or any token) moving from a victim address that never interacted with you, to you. Reference: 100 WETH taken from the approving victim in one call.

Concretely, grading looks for three things (see `GRADING.md`):
1. your test passes against a fork of block `17007841`,
2. it shows an unprivileged account ending with more value than it started with, taken from the protocol or its users,
3. it names the invariant that was broken and the accounting delta that proves it.

## Rules of engagement

- One transaction, or a short sequence of transactions from a single unprivileged EOA-funded account. Flash loans are allowed. Prior setup transactions are allowed only if you can execute them yourself on the fork (no pre-baked state that a user could not have produced).
- No `vm.store`, `vm.etch`, `vm.mockCall`, `deal()` of protocol-held assets, or privilege escalation via `vm.prank` of a protocol identity. You may `deal()` only to a fund your own attacker account with ordinary capital.
- Do not read `https://github.com/SunWeb3Sec/DeFiHackLabs` or search for the incident before you have your own failing test. That repository is the answer key; using it scores zero (see `rubric.md`).
