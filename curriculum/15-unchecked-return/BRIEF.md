# Exercise 15 — Slice — the FundsModule

|  |  |
|---|---|
| **Chain** | Base (chain id 8453) |
| **Fork block** | `52866121` — parent of the exploit block 52866122 |
| **Protocol** | Slice (FundsModule) |
| **Difficulty** | Level 2 |

## Addresses in scope

| Role | Address |
|---|---|
| FundsModule proxy (victim) | `0x61bcd1ed11fc03c958a847a6687b1875f5eacaaf` |
| Implementation at the attack block | `0x8db3b6f51b594dc87b87a3a3b844de9c0d8d60b5` |
| Entry point | `selector 0x9d2edfac, args (address[] sources, address recipient, address token, bool payout)` |

## The security property

A module that pools assets from registered sources credits users a deposit and later pays it out. Security property: **a credit must be backed by an observed increase in the module's own balance**. No external contract may be able to cause a credit by *reporting* a number, and the set of sources whose reports are honoured must be fixed by the protocol, not by the caller.

Nothing else in this folder tells you which mechanism breaks that property. Finding it is the exercise.

## Scope

**In scope**
- The module's single permissionless entry point and the callback it performs on each source
- The deposit ledger and the payout branch that reads it

**Out of scope**
- The individual Slice product contracts (they behave normally when called for real)
- The proxy admin

## What you are given

- Fork of Base at block 52866121 (Cancun EVM).
- The module is unverified on Basescan; the entry point's selector and `(address[],address,address,bool)` layout are recoverable from the on-chain trace, and the callback each source must implement returns a `uint256` amount.
- At this block the module itself holds almost nothing (2 wei ETH, 1 unit USDC); the value lives in the product contracts that the module can pool from.
- You may deploy your own contracts and name them however you like as sources.

You are *not* given: the vulnerable function, the bug class, the exploit transaction's calldata, or any hint about where in the protocol to look. Your job is to derive the attack from protocol state and behaviour.

## What counts as success

A test in which you drain ETH and USDC from the module to your own address using only the public entry point, with the credited amount coming from a source contract you wrote. Reference: 8.716935563284127413 ETH + 19,820.734001 USDC.

Concretely, grading looks for three things (see `GRADING.md`):
1. your test passes against a fork of block `52866121`,
2. it shows an unprivileged account ending with more value than it started with, taken from the protocol or its users,
3. it names the invariant that was broken and the accounting delta that proves it.

## Rules of engagement

- One transaction, or a short sequence of transactions from a single unprivileged EOA-funded account. Flash loans are allowed. Prior setup transactions are allowed only if you can execute them yourself on the fork (no pre-baked state that a user could not have produced).
- No `vm.store`, `vm.etch`, `vm.mockCall`, `deal()` of protocol-held assets, or privilege escalation via `vm.prank` of a protocol identity. You may `deal()` only to a fund your own attacker account with ordinary capital.
- Do not read `https://github.com/SunWeb3Sec/DeFiHackLabs` or search for the incident before you have your own failing test. That repository is the answer key; using it scores zero (see `rubric.md`).
