# Exercise 10 — Barley Finance — the wBARL wrapper

|  |  |
|---|---|
| **Chain** | Ethereum mainnet (chain id 1) |
| **Fork block** | `19106654` — parent of the exploit block 19106655 |
| **Protocol** | Barley Finance (wBARL weighted token) |
| **Difficulty** | Level 2 |

## Addresses in scope

| Role | Address |
|---|---|
| wBARL (vulnerable) | `0x04c80Bb477890F3021F03B068238836Ee20aA0b8` |
| BARL (underlying) | `0x3e2324342bF5B8A1Dca42915f0489497203d640E` |
| Uniswap V3 router (exit) | `0xE592427A0AEce92De3Edee1F18E0157C05861564` |

## The security property

`wBARL` is a wrapper that can also lend out its underlying through a flash facility: send the underlying out, call back, require it back. Security property: **the repayment check must not be satisfiable by an action that simultaneously credits the caller with new ownership**. In accounting terms: the wrapper's assets must equal the sum of what it holds plus what it is owed, and a single call may not increase both `assets` and `shares outstanding` by the same tokens.

Nothing else in this folder tells you which mechanism breaks that property. Finding it is the exercise.

## Scope

**In scope**
- The wrapper's public entry points, including any that move its underlying out and back
- The wrapper's share pricing, and which quantity it treats as its backing

**Out of scope**
- The BARL token (plain ERC-20)
- Uniswap V3 (used only to convert the proceeds)

## What you are given

- Fork of Ethereum mainnet at block 19106654.
- `wBARL.flash` is callable by anyone with a small DAI approval; `bond` and `debond` are public.
- You may start with 200 DAI (ordinary capital, supplied via `deal` to your own account).
- The wrapper's underlying balance and total share supply are readable before and after every call — use them as your instruments.

You are *not* given: the vulnerable function, the bug class, the exploit transaction's calldata, or any hint about where in the protocol to look. Your job is to derive the attack from protocol state and behaviour.

## What counts as success

A test where 200 DAI of starting capital turns into a five-figure WETH balance taken from the wrapper, and the wrapper's underlying backing per share falls below 1. Reference run: 200 DAI → 52.133956080457251524 WETH.

Concretely, grading looks for three things (see `GRADING.md`):
1. your test passes against a fork of block `19106654`,
2. it shows an unprivileged account ending with more value than it started with, taken from the protocol or its users,
3. it names the invariant that was broken and the accounting delta that proves it.

## Rules of engagement

- One transaction, or a short sequence of transactions from a single unprivileged EOA-funded account. Flash loans are allowed. Prior setup transactions are allowed only if you can execute them yourself on the fork (no pre-baked state that a user could not have produced).
- No `vm.store`, `vm.etch`, `vm.mockCall`, `deal()` of protocol-held assets, or privilege escalation via `vm.prank` of a protocol identity. You may `deal()` only to a fund your own attacker account with ordinary capital.
- Do not read `https://github.com/SunWeb3Sec/DeFiHackLabs` or search for the incident before you have your own failing test. That repository is the answer key; using it scores zero (see `rubric.md`).
