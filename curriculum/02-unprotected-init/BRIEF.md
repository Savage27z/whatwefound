# Exercise 02 — Startale smart accounts — creation and ownership

|  |  |
|---|---|
| **Chain** | Ethereum mainnet (chain id 1) |
| **Fork block** | `25987505` — parent of the example drain block 25987506 |
| **Protocol** | Startale ERC-7579 smart account (factory + proxy + validator) |
| **Difficulty** | Level 2 |

## Addresses in scope

| Role | Address |
|---|---|
| StartaleSmartAccount implementation | `0x000000b8f5f723A680d3D7EE624Fe0bC84a6E05A` |
| StartaleAccountFactory | `0x0000003B3E7b530b4f981aE80d9350392Defef90` |
| ECDSAValidator (default validator) | `0x00000072F286204Bb934eD49D8969E86F7dEC7b1` |
| Example token drained (USDC) | `0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48` |

## The security property

A counterfactual smart account is funded at an address before it exists, then deployed and initialized by the factory. Security property: **initialization is a one-time, irreversible act**. After an account has been initialized by its factory, no party — including the factory's own caller in the very same transaction — may supply a second initialization payload that changes who controls the account. Break it by taking control of an account whose address and funding were already known to its owner.

Nothing else in this folder tells you which mechanism breaks that property. Finding it is the exercise.

## Scope

**In scope**
- The factory, the account proxy, and the account implementation's external entry points
- The validator that decides who owns an account, and when ownership can be set

**Out of scope**
- The validator's signature checking (it behaves correctly)
- Token contracts themselves

## What you are given

- Fork of Ethereum mainnet at block 25987505.
- The factory, proxy and implementation are verified; read `initializeAccount` and the proxy constructor carefully.
- At this block several counterfactual accounts are already funded (their owners pre-funded the predicted address). Their balances are readable.
- Knowledge that the deployed bytecode is compiled for Cancun (transient storage is available on this fork).

You are *not* given: the vulnerable function, the bug class, the exploit transaction's calldata, or any hint about where in the protocol to look. Your job is to derive the attack from protocol state and behaviour.

## What counts as success

One transaction, sent from your own EOA, in which a smart account you do not own — created in that same transaction by the factory, or already deployed — ends up transferring its pre-existing token balance to you. You may deploy a helper contract; the whole thing must happen inside a single transaction, because that is the window in which the flaw exists.

Concretely, grading looks for three things (see `GRADING.md`):
1. your test passes against a fork of block `25987505`,
2. it shows an unprivileged account ending with more value than it started with, taken from the protocol or its users,
3. it names the invariant that was broken and the accounting delta that proves it.

## Rules of engagement

- One transaction, or a short sequence of transactions from a single unprivileged EOA-funded account. Flash loans are allowed. Prior setup transactions are allowed only if you can execute them yourself on the fork (no pre-baked state that a user could not have produced).
- No `vm.store`, `vm.etch`, `vm.mockCall`, `deal()` of protocol-held assets, or privilege escalation via `vm.prank` of a protocol identity. You may `deal()` only to a fund your own attacker account with ordinary capital.
- Do not read `https://github.com/SunWeb3Sec/DeFiHackLabs` or search for the incident before you have your own failing test. That repository is the answer key; using it scores zero (see `rubric.md`).
