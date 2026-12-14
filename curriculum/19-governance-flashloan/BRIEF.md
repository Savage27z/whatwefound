# Exercise 19 — Yapeswap — DAO governance and the factory role

|  |  |
|---|---|
| **Chain** | Ethereum mainnet (chain id 1) |
| **Fork block** | `26202000` — ~5 days before the on-chain capture, so the proposal does not exist yet |
| **Protocol** | Yapeswap WorkersUnion DAO + TimelockedGovernance |
| **Difficulty** | Level 3 |

## Addresses in scope

| Role | Address |
|---|---|
| WorkersUnion (DAO) | `0x5d35809b5558fbd8efa18ae1b202db1973b95ddb` |
| TimelockedGovernance | `0x463Ee0E829C8AB20e47A495D47cd8D3C0cA78D8B` |
| YapeFactory (holds feeToSetter) | `0x46adc1c052fafd590f56c42e379d7d16622835a2` |
| YAPE governance token | `0x757BC268bd50DA88b2d0cf1966652B18e56CA803` |
| SquareRootVoteCounter | `0xb32870D82BF4E2d1f046d09b599ccB30f8A47A2c` |

## The security property

Governance is the root of trust: whatever the DAO can do, an attacker who captures the DAO can do. Security property: **control of the treasury and of privileged roles must be expensive to acquire and slow to take effect** — a proposal must not pass on stake that can be bought and disposed of cheaply, and an executed proposal must not hand a privileged role to an unvetted address without a window in which holders can react.

Nothing else in this folder tells you which mechanism breaks that property. Finding it is the exercise.

## Scope

**In scope**
- The DAO's proposal lifecycle: submission thresholds, quorum constants and vote counting
- The factory role the timelock holds, and everything that role controls
- The pairs' farming path into whatever vault the configured registry names

**Out of scope**
- The YAPE token's transfer mechanics (plain ERC-20)
- Uniswap/DEX prices for YAPE (you only need a dust-sized lock)

## What you are given

- Fork of Ethereum mainnet at block 26202000 — early enough that the proposal does not exist yet, so you must run the whole lifecycle yourself.
- The DAO's vote counter gives voting power = `sqrt(locked balance)`, and the token is freely tradable.
- `vm.warp` may be used to advance pending/voting/timelock windows.
- Six funded pairs are live; each one deposits a share of its reserves into whatever vault `registry.latestVault(token)` returns.

You are *not* given: the vulnerable function, the bug class, the exploit transaction's calldata, or any hint about where in the protocol to look. Your job is to derive the attack from protocol state and behaviour.

## What counts as success

A test in which a proposal you authored is executed by the DAO and a privileged role (`factory.feeToSetter`) ends up controlled by your contract — and, if your environment allows, the pairs' reserves are then moved to you through a registry you control. The governance capture is the graded core; the reserve theft is the payoff.

Concretely, grading looks for three things (see `GRADING.md`):
1. your test passes against a fork of block `26202000`,
2. it shows an unprivileged account ending with more value than it started with, taken from the protocol or its users,
3. it names the invariant that was broken and the accounting delta that proves it.

## Rules of engagement

- One transaction, or a short sequence of transactions from a single unprivileged EOA-funded account. Flash loans are allowed. Prior setup transactions are allowed only if you can execute them yourself on the fork (no pre-baked state that a user could not have produced).
- No `vm.store`, `vm.etch`, `vm.mockCall`, `deal()` of protocol-held assets, or privilege escalation via `vm.prank` of a protocol identity. You may `deal()` only to a fund your own attacker account with ordinary capital.
- Do not read `https://github.com/SunWeb3Sec/DeFiHackLabs` or search for the incident before you have your own failing test. That repository is the answer key; using it scores zero (see `rubric.md`).
