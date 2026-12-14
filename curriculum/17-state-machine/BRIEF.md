# Exercise 17 — Fence Finance — a tranche credit facility

|  |  |
|---|---|
| **Chain** | Avalanche C-Chain (chain id 43114) |
| **Fork block** | `98731442` — state immediately before the first draw (the exploit replays the same draw one UTC day later) |
| **Protocol** | Fence Finance / Valinor Digital tranche pool |
| **Difficulty** | Level 3 |

## Addresses in scope

| Role | Address |
|---|---|
| TranchePool (victim) | `0xe25cb545bdd47a8ec2d08001cb5661b00d47621a` |
| Facility / strategy contract | `0x0e710a20376ae1e18316b0a270889d665a6918b2` |
| Aave V3 pool (flash source) | `Avalanche Aave v3` |

## The security property

A credit facility lets a borrower draw principal up to a funded limit and repays it in scheduled instalments. Security property: **cumulative drawn principal must never exceed funded principal, and outstanding principal may only fall when cash actually arrives**. A time-based transition (a new day, a new epoch) may change schedules and accruals, but must never restore borrowing capacity that has already been used.

Nothing else in this folder tells you which mechanism breaks that property. Finding it is the exercise.

## Scope

**In scope**
- The facility's draw path and the periodic settlement it depends on
- The permissionless borrower onboarding path

**Out of scope**
- The unverified pool's human-readable function names (recover selectors from the trace)
- Aave (flash source only)

## What you are given

- Fork of Avalanche C-Chain at block 98731441 (Cancun EVM).
- The pool and facility are unverified; the draw calldata layout can be recovered from the two on-chain draw transactions at blocks 98731442 and the following UTC day.
- The borrower side is permissionless: a fresh contract can open a facility naming itself borrower.
- You may use an Aave v3 flash loan to fund the principal, and you may `vm.warp` across the UTC midnight boundary.

You are *not* given: the vulnerable function, the bug class, the exploit transaction's calldata, or any hint about where in the protocol to look. Your job is to derive the attack from protocol state and behaviour.

## What counts as success

A test where your freshly created borrower draws the full principal, waits for the daily boundary, and then draws the same amount again — this time taking the pool's own liquidity. Reference: 1,013,353.611686 USDC, leaving the pool at 0.

Concretely, grading looks for three things (see `GRADING.md`):
1. your test passes against a fork of block `98731442`,
2. it shows an unprivileged account ending with more value than it started with, taken from the protocol or its users,
3. it names the invariant that was broken and the accounting delta that proves it.

## Rules of engagement

- One transaction, or a short sequence of transactions from a single unprivileged EOA-funded account. Flash loans are allowed. Prior setup transactions are allowed only if you can execute them yourself on the fork (no pre-baked state that a user could not have produced).
- No `vm.store`, `vm.etch`, `vm.mockCall`, `deal()` of protocol-held assets, or privilege escalation via `vm.prank` of a protocol identity. You may `deal()` only to a fund your own attacker account with ordinary capital.
- Do not read `https://github.com/SunWeb3Sec/DeFiHackLabs` or search for the incident before you have your own failing test. That repository is the answer key; using it scores zero (see `rubric.md`).
