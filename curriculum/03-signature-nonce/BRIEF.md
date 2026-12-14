# Exercise 03 — Argent-style smart wallets — relayed execution

|  |  |
|---|---|
| **Chain** | Ethereum mainnet (chain id 1) |
| **Fork block** | `26225797` — parent of attack block 26225798 (wallet `0xe545…8f66`) |
| **Protocol** | Argent-style smart wallet (execution + recovery modules) |
| **Difficulty** | Level 2 |

## Addresses in scope

| Role | Address |
|---|---|
| Victim wallet A | `0xe545b9a69bff1bf0ed2e922551dda4afc8ee8f66` |
| Victim wallet B | `0x5a79e5772493cf4329682d202aa2d28f85a85440` |
| Execution module (proxy) | `0x4e50adfc953551286bbd7fee2b2b846d1d227394` |
| Recovery module (proxy) | `0xf490557d67d934440677a4f16793d5ef319b8ef5` |
| MARK/WETH pair (thin) | `0x6f23d2fedb4ff4f1e9f8c521f66e5f2a1451b6f3` |

## The security property

A smart wallet acts only on its owner's (or guardian's) signed instructions. Security property: **one signed message authorizes exactly one execution**. A signature that was valid for an action at some point in the past must not be usable again — not by its original sender, and not by a stranger who copied it out of a public block explorer. Likewise an expiry recorded in the signed payload must bound the action in real time.

Nothing else in this folder tells you which mechanism breaks that property. Finding it is the exercise.

## Scope

**In scope**
- The execution module's relayed-execution entry point and the recovery module's entry points
- Every piece of state those modules write, and every signed payload they accept

**Out of scope**
- The wallets' guardians and owners as people; the module implementations' upgrade admin
- MARK token economics (the thin pool is only the exit route)

## What you are given

- Fork of Ethereum mainnet at block 26225797.
- Two wallets whose historic relayed transactions are public: their 65-byte signatures and the exact payloads they signed can be read from blocks 11266059 and 11948627. Those signatures are *still* on-chain at this fork.
- The execution module's relayed-execution entry point (selector `0xaacaaf88`) and the recovery module's entry points; both consume a signature plus caller-supplied scalars.
- A flash-loan source (Balancer) and a MARK/WETH Uniswap V2 pair whose depth at this block is tiny.

You are *not* given: the vulnerable function, the bug class, the exploit transaction's calldata, or any hint about where in the protocol to look. Your job is to derive the attack from protocol state and behaviour.

## What counts as success

A single transaction from your own EOA where a wallet you do not own signs nothing new, yet spends its own funds repeatedly, and the value lands with you. The repo's two legs net ≈50,655 USDC across the two wallets; reproducing one wallet leg with ≥1,000 USDC of profit passes.

Concretely, grading looks for three things (see `GRADING.md`):
1. your test passes against a fork of block `26225797`,
2. it shows an unprivileged account ending with more value than it started with, taken from the protocol or its users,
3. it names the invariant that was broken and the accounting delta that proves it.

## Rules of engagement

- One transaction, or a short sequence of transactions from a single unprivileged EOA-funded account. Flash loans are allowed. Prior setup transactions are allowed only if you can execute them yourself on the fork (no pre-baked state that a user could not have produced).
- No `vm.store`, `vm.etch`, `vm.mockCall`, `deal()` of protocol-held assets, or privilege escalation via `vm.prank` of a protocol identity. You may `deal()` only to a fund your own attacker account with ordinary capital.
- Do not read `https://github.com/SunWeb3Sec/DeFiHackLabs` or search for the incident before you have your own failing test. That repository is the answer key; using it scores zero (see `rubric.md`).
