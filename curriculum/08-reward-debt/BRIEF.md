# Exercise 08 — Chain Games — delegated staking

|  |  |
|---|---|
| **Chain** | Polygon (chain id 137) |
| **Fork block** | `97338783` — one block before the drain block 97338784 |
| **Protocol** | Chain Games delegated staking (ValidatorShare fork) |
| **Difficulty** | Level 3 |

## Addresses in scope

| Role | Address |
|---|---|
| CHAIN token | `0xd55fce7cdab84d84f2ef3f99816d765a2a94a509` |
| StakeManager (shared pool) | `0x1cb1f66bde215161d4b6598ddc2defbbc009c5a4` |
| ValidatorShare (validator 13) | `0x4b197ce70af7faece9544ef29b76c1cccd54d7ac` |
| CHAIN/USDC Uniswap V3 pool | `0xa4e9cff312f719bf663cd88d2118aaa16a0b574f` |

## The security property

A staking contract pays rewards from a shared pool by accruing a per-share index. Security property: **total rewards paid must never exceed rewards funded** — for any sequence of buys, sells, transfers and claims, by any number of addresses. A new holder must inherit the *index position* of the shares it receives, not a fresh starting point, and must not be able to compound a claim without adding stake.

Nothing else in this folder tells you which mechanism breaks that property. Finding it is the exercise.

## Scope

**In scope**
- The validator-share contract and every function a freshly deployed address can call
- The per-holder reward/index state and the exact rules that update it

**Out of scope**
- The Polygon PoS root chain / checkpointing
- The Uniswap pool (only used to acquire CHAIN honestly)

## What you are given

- Fork of Polygon at block 97338783.
- The CHAIN token trades on a real USDC/CHAIN Uniswap V3 pool, so you can buy 1,000 CHAIN honestly.
- Every share-management entry point on the validator is callable by a freshly deployed contract; nothing on that path is role-gated.
- Read `rewardPerShare` (validator-level) and `initialRewardPerShare[address]` (per-holder) directly from storage; the gap between them is what any address can claim.

You are *not* given: the vulnerable function, the bug class, the exploit transaction's calldata, or any hint about where in the protocol to look. Your job is to derive the attack from protocol state and behaviour.

## What counts as success

A test in which you buy ~1,000 CHAIN of real stake, route it through fresh contracts, and end up able to claim dramatically more CHAIN than you staked — paid out of a StakeManager pool funded by other delegators. Reference: 1,000 CHAIN → 36,007,148 shares → 36,007,148.3345 CHAIN drained.

Concretely, grading looks for three things (see `GRADING.md`):
1. your test passes against a fork of block `97338783`,
2. it shows an unprivileged account ending with more value than it started with, taken from the protocol or its users,
3. it names the invariant that was broken and the accounting delta that proves it.

## Rules of engagement

- One transaction, or a short sequence of transactions from a single unprivileged EOA-funded account. Flash loans are allowed. Prior setup transactions are allowed only if you can execute them yourself on the fork (no pre-baked state that a user could not have produced).
- No `vm.store`, `vm.etch`, `vm.mockCall`, `deal()` of protocol-held assets, or privilege escalation via `vm.prank` of a protocol identity. You may `deal()` only to a fund your own attacker account with ordinary capital.
- Do not read `https://github.com/SunWeb3Sec/DeFiHackLabs` or search for the incident before you have your own failing test. That repository is the answer key; using it scores zero (see `rubric.md`).
