# Exercise 05 — Wise Lending — a young market

|  |  |
|---|---|
| **Chain** | Ethereum mainnet (chain id 1) |
| **Fork block** | `18342120` — parent of the exploit block 18342121 |
| **Protocol** | Wise Lending |
| **Difficulty** | Level 2 |

## Addresses in scope

| Role | Address |
|---|---|
| WiseLending | `0x84524bAa1951247b3A2617A843e6eCe915Bb9674` |
| PositionNFTs (position ids) | `0x9D6d4e2AfAB382ae9B52807a4B36A8d2Afc78b07` |
| WBTC (the donated asset) | `0x2260FAC5E5542a773Aa44fBCfeDf7C193bc2C599` |
| Balancer Vault (flash source) | `0xBA12222222228d8Ba445958a75a0704d566BF2C8` |

## The security property

In a pooled lender, deposits are claims. Security property: **the value of one share, in underlying, must only change as interest accrues — never because someone transferred tokens to the pool's address**. Equivalently: for every account, (shares × share price) must remain redeemable, the sum of all shares must be backed by the pool's assets, and no withdrawal may pay out underlying while burning zero shares.

Nothing else in this folder tells you which mechanism breaks that property. Finding it is the exercise.

## Scope

**In scope**
- The lending contract's deposit, withdraw and borrow entry points and the share arithmetic they use
- The position registry, and how one address can hold several positions

**Out of scope**
- The tokens themselves; Aave aTokens used as deposit assets
- The interest-rate model

## What you are given

- Fork of Ethereum mainnet at block 18342120.
- Deposits, withdrawals and borrows are permissionless; positions are NFTs you can mint for yourself, and every pool-level quantity the contract exposes is readable after each call.
- Every pool-level quantity the contract exposes is readable at any time — including the two components of its share price, which you can sample after each call.
- 50 WBTC of flash liquidity is available for free from Balancer.

You are *not* given: the vulnerable function, the bug class, the exploit transaction's calldata, or any hint about where in the protocol to look. Your job is to derive the attack from protocol state and behaviour.

## What counts as success

One transaction in which you deposit a small, honest amount into a fresh market and leave with materially more of that asset (or of a borrowed asset) than you put in, with the difference coming from the pool's other depositors. Reference run: 2 WBTC in, a large multi-asset basket out.

Concretely, grading looks for three things (see `GRADING.md`):
1. your test passes against a fork of block `18342120`,
2. it shows an unprivileged account ending with more value than it started with, taken from the protocol or its users,
3. it names the invariant that was broken and the accounting delta that proves it.

## Rules of engagement

- One transaction, or a short sequence of transactions from a single unprivileged EOA-funded account. Flash loans are allowed. Prior setup transactions are allowed only if you can execute them yourself on the fork (no pre-baked state that a user could not have produced).
- No `vm.store`, `vm.etch`, `vm.mockCall`, `deal()` of protocol-held assets, or privilege escalation via `vm.prank` of a protocol identity. You may `deal()` only to a fund your own attacker account with ordinary capital.
- Do not read `https://github.com/SunWeb3Sec/DeFiHackLabs` or search for the incident before you have your own failing test. That repository is the answer key; using it scores zero (see `rubric.md`).
