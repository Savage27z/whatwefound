# Exercise 14 — DeFiPlaza — adding and removing liquidity

|  |  |
|---|---|
| **Chain** | Ethereum mainnet (chain id 1) |
| **Fork block** | `20240538` — parent of the drain block 20240539 |
| **Protocol** | DeFiPlaza (multi-asset AMM) |
| **Difficulty** | Level 3 |

## Addresses in scope

| Role | Address |
|---|---|
| DeFiPlaza (vulnerable) | `0xE68c1d72340aEeFe5Be76eDa63AE2f4bc7514110` |
| DFP2 pool token | `0x2F57430a6ceDA85a67121757785877b4a71b8E6D` |
| Listed assets | `16 tokens incl. WBTC, LINK, DAI, USDC, WETH, USDT, MKR, CRV…` |

## The security property

A multi-asset pool lets an LP redeem their pro-rata share into a single chosen asset. Security property: **a redemption may never pay out more of an asset than the redeemer's share of that asset, and must never leave the pool with zero of an asset while other assets remain**. More generally, for every operation, `reserve_i_after ≥ reserve_i_before × (1 − share_redeemed)` for each asset `i`.

Nothing else in this folder tells you which mechanism breaks that property. Finding it is the exercise.

## Scope

**In scope**
- The pool's liquidity add/remove and swap entry points
- The per-asset fraction arithmetic used when an LP exits into a single asset

**Out of scope**
- The AAVE/Balancer flash loans (capital only)
- The 16 listed tokens themselves

## What you are given

- Fork of Ethereum mainnet at block 20240538.
- The pool's ABI is public: you can add liquidity as a basket of assets, swap between any two listed assets, and redeem LP into a single chosen asset.
- All reserves are readable; the pool holds 16 assets and the code assumes every asset's reserve is non-zero.
- You can borrow a very large basket (Aave v3 + Balancer) so that you can become the dominant LP.

You are *not* given: the vulnerable function, the bug class, the exploit transaction's calldata, or any hint about where in the protocol to look. Your job is to derive the attack from protocol state and behaviour.

## What counts as success

A test where, having become the dominant LP, you empty the pool one asset at a time — each step removing an asset entirely — and the sum you take out is greater than the capital you put in. Reference: the whole pool drained (~$200K); the front-running MEV bot took ~$24K with the same transaction.

Concretely, grading looks for three things (see `GRADING.md`):
1. your test passes against a fork of block `20240538`,
2. it shows an unprivileged account ending with more value than it started with, taken from the protocol or its users,
3. it names the invariant that was broken and the accounting delta that proves it.

## Rules of engagement

- One transaction, or a short sequence of transactions from a single unprivileged EOA-funded account. Flash loans are allowed. Prior setup transactions are allowed only if you can execute them yourself on the fork (no pre-baked state that a user could not have produced).
- No `vm.store`, `vm.etch`, `vm.mockCall`, `deal()` of protocol-held assets, or privilege escalation via `vm.prank` of a protocol identity. You may `deal()` only to a fund your own attacker account with ordinary capital.
- Do not read `https://github.com/SunWeb3Sec/DeFiHackLabs` or search for the incident before you have your own failing test. That repository is the answer key; using it scores zero (see `rubric.md`).
