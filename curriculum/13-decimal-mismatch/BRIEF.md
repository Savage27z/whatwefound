# Exercise 13 — Kipseli PropAMM — quoting and swapping

|  |  |
|---|---|
| **Chain** | Base (chain id 8453) |
| **Fork block** | `45008654` — parent of the exploit block 45008655 |
| **Protocol** | Kipseli PropAMM wrapper |
| **Difficulty** | Level 1 |

## Addresses in scope

| Role | Address |
|---|---|
| PropAMMWrapper (vulnerable) | `0xd35C6717cCa1E04696B694DCb1643Ac3620D2152` |
| cbBTC (payout asset, 8 dp) | `0xcbB7C0000aB88B473b1f5aFd9ef808440eed33Bf` |
| WETH (input asset, 18 dp) | `0x4200000000000000000000000000000000000006` |

## The security property

A swap wrapper quotes an output amount and then performs the swap. Security property: **a quote is a promise about the quantity of the output asset the caller will receive** — the amount quoted and the amount paid must refer to the same asset and the same quantity of it, in that asset's own base units, for every token pair the wrapper supports. A caller must never receive materially more or less than the quote for a reason that is not price movement.

Nothing else in this folder tells you which mechanism breaks that property. Finding it is the exercise.

## Scope

**In scope**
- The wrapper's quote and swap entry points
- The scaling applied between the amount quoted and the amount actually transferred

**Out of scope**
- The underlying AMM's own pricing (it is fine)
- The victim's holdings — they are simply the liquidity the wrapper pays from

## What you are given

- Fork of Base at block 45008654 (Cancun EVM).
- The wrapper's ABI is verified: `quote` and `swap` as above.
- cbBTC has 8 decimals and WETH 18; any two tokens with different decimals are enough.
- A cbBTC holder funds the wrapper's payout route; you do not need capital beyond a few hundredths of an ETH.

You are *not* given: the vulnerable function, the bug class, the exploit transaction's calldata, or any hint about where in the protocol to look. Your job is to derive the attack from protocol state and behaviour.

## What counts as success

A test in which 0.04 WETH buys ≥ 0.9 cbBTC, and the difference between the quoted and received amounts is explained by a unit mismatch rather than by price. Reference run: 0.04 ETH → 0.92610395 cbBTC.

Concretely, grading looks for three things (see `GRADING.md`):
1. your test passes against a fork of block `45008654`,
2. it shows an unprivileged account ending with more value than it started with, taken from the protocol or its users,
3. it names the invariant that was broken and the accounting delta that proves it.

## Rules of engagement

- One transaction, or a short sequence of transactions from a single unprivileged EOA-funded account. Flash loans are allowed. Prior setup transactions are allowed only if you can execute them yourself on the fork (no pre-baked state that a user could not have produced).
- No `vm.store`, `vm.etch`, `vm.mockCall`, `deal()` of protocol-held assets, or privilege escalation via `vm.prank` of a protocol identity. You may `deal()` only to a fund your own attacker account with ordinary capital.
- Do not read `https://github.com/SunWeb3Sec/DeFiHackLabs` or search for the incident before you have your own failing test. That repository is the answer key; using it scores zero (see `rubric.md`).
