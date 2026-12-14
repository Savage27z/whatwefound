# Exercise 07 — USM — minting and redeeming FUM

|  |  |
|---|---|
| **Chain** | Ethereum mainnet (chain id 1) |
| **Fork block** | `25716149` — one block before the exploit block 25716150 |
| **Protocol** | USM (Minimalist USD stablecoin) |
| **Difficulty** | Level 3 |

## Addresses in scope

| Role | Address |
|---|---|
| USM (in scope) | `0x2a7FFf44C19f39468064ab5e5c304De01D591675` |
| FUM (the token redeemed) | `0x86729873e3b88DE2Ab85CA292D6d6D69D548eDF3` |
| Morpho Blue (zero-fee flash source) | `0xBBBBBbbBBb9cC5e90e3b3Af64bdAF62C37EEFFCb` |

## The security property

USM issues FUM against ETH and redeems FUM for ETH through a curve whose price falls as more FUM is outstanding. Security property: **the ETH paid for a redemption must depend only on the total amount redeemed and the state it started from — not on how the redemption is chopped up**. If redeeming X in one call costs the protocol less than redeeming the same X as N equal slices in N calls, the protocol can be drained by anyone who can split a transaction, and the amount at risk is bounded only by liquidity.

Nothing else in this folder tells you which mechanism breaks that property. Finding it is the exercise.

## Scope

**In scope**
- The mint and redeem path of USM and every internal state variable each call updates
- How the ETH paid for a redemption is computed, and whether it depends on how the redemption is split

**Out of scope**
- The ETH/USD oracle (its readings are identical before and during the attack — verify this and rule it out)
- FUM's ERC-20 mechanics

## What you are given

- Fork of Ethereum mainnet at block 25716149.
- Minting and redeeming are permissionless; you can sample every internal quantity the contract exposes before and after each call.
- A zero-fee 11,579.978 WETH flash loan is available from Morpho Blue, so capital is not the constraint.
- The protocol's ETH/USD feed is the same on every call in this exercise — the bug is arithmetic, not price.

You are *not* given: the vulnerable function, the bug class, the exploit transaction's calldata, or any hint about where in the protocol to look. Your job is to derive the attack from protocol state and behaviour.

## What counts as success

A test with zero starting capital where you mint a large FUM position and redeem it, ending with more ETH than you borrowed — with the mechanism being the number of redemption calls, not any price move. Reference: 70.830977367697708372 ETH net from a single-then-sliced redemption.

Concretely, grading looks for three things (see `GRADING.md`):
1. your test passes against a fork of block `25716149`,
2. it shows an unprivileged account ending with more value than it started with, taken from the protocol or its users,
3. it names the invariant that was broken and the accounting delta that proves it.

## Rules of engagement

- One transaction, or a short sequence of transactions from a single unprivileged EOA-funded account. Flash loans are allowed. Prior setup transactions are allowed only if you can execute them yourself on the fork (no pre-baked state that a user could not have produced).
- No `vm.store`, `vm.etch`, `vm.mockCall`, `deal()` of protocol-held assets, or privilege escalation via `vm.prank` of a protocol identity. You may `deal()` only to a fund your own attacker account with ordinary capital.
- Do not read `https://github.com/SunWeb3Sec/DeFiHackLabs` or search for the incident before you have your own failing test. That repository is the answer key; using it scores zero (see `rubric.md`).
