# Exercise 16 — DIP on PancakeSwap — a taxed token in a pair

|  |  |
|---|---|
| **Chain** | BNB Chain (chain id 56) |
| **Fork block** | `104598278` — parent of the exploit block 104598279 |
| **Protocol** | DIP token / PancakeSwap V2 pair (AIC-DIP) |
| **Difficulty** | Level 2 |

## Addresses in scope

| Role | Address |
|---|---|
| DIP token (taxed, 6% on sells) | `0x6C60bf5DB0670ae94489d3DdE2c60f271625dB50` |
| AIC token | `0x524c72268E2053bB356Ecb4C1364B5BB74644405` |
| AIC/DIP pair (victim) | `0xF7D8267D01D1104Da2Dd30828aA9C0E1647919ef` |
| AIC/NEX pair (flash source) | `0xF8331a897C5F32B57EAb394af8ADF0D00003CAE1` |

## The security property

A constant-product pool must stay arbitrage-free with respect to its own reserves. Security property: **a pair's recorded reserves may only change as a settlement of a trade — tokens in against tokens out at the curve** — and a user must never be able to lower one side of the curve without paying the other side. In particular, a token whose transfers are taxed must not be able to move the curve by being moved.

Nothing else in this folder tells you which mechanism breaks that property. Finding it is the exercise.

## Scope

**In scope**
- The AIC/DIP pair's public functions, and any of them that can change its recorded reserves
- The DIP token's transfer behaviour and how the router interacts with it

**Out of scope**
- The AIC/NEX pair (flash source only)
- USDC (exit only)

## What you are given

- Fork of BNB Chain at block 104598278.
- DIP charges a fee on transfers; the router at 0x10ED43… is the standard Pancake router, and every function on the AIC/DIP pair is public.
- The pair's `getReserves()` and `balanceOf(pair)` are both readable and will disagree during a taxed transfer — that disagreement is the lever.
- 19M AIC of flash liquidity is available from the AIC/NEX pair.

You are *not* given: the vulnerable function, the bug class, the exploit transaction's calldata, or any hint about where in the protocol to look. Your job is to derive the attack from protocol state and behaviour.

## What counts as success

A test where, starting with no capital, you end with ≥ 100,000 USDC by manipulating the AIC/DIP pair's recorded reserves rather than by trading at a fair price. Reference: 111,102.040333740421272058 USDC profit.

Concretely, grading looks for three things (see `GRADING.md`):
1. your test passes against a fork of block `104598278`,
2. it shows an unprivileged account ending with more value than it started with, taken from the protocol or its users,
3. it names the invariant that was broken and the accounting delta that proves it.

## Rules of engagement

- One transaction, or a short sequence of transactions from a single unprivileged EOA-funded account. Flash loans are allowed. Prior setup transactions are allowed only if you can execute them yourself on the fork (no pre-baked state that a user could not have produced).
- No `vm.store`, `vm.etch`, `vm.mockCall`, `deal()` of protocol-held assets, or privilege escalation via `vm.prank` of a protocol identity. You may `deal()` only to a fund your own attacker account with ordinary capital.
- Do not read `https://github.com/SunWeb3Sec/DeFiHackLabs` or search for the incident before you have your own failing test. That repository is the answer key; using it scores zero (see `rubric.md`).
