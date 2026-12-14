# Exercise 18 — Prime Finance — a signed price feed

|  |  |
|---|---|
| **Chain** | HyperEVM (Hyperliquid EVM) (chain id 999) |
| **Fork block** | `46060986` — parent of the exploit block 46060987 |
| **Protocol** | Prime Finance lending market + DataStreamConsumer oracle (HyperEVM) |
| **Difficulty** | Level 3 |

## Addresses in scope

| Role | Address |
|---|---|
| DataStreamConsumer (oracle) | `0x04EDBF3904789d80B0C991e0B66577F2208A2bE6` |
| Chainlink Verifier proxy | `0x60faa7fac949af392dfc858f5d97e3eefa07e9eb` |
| Lending pool (victim, Aave fork) | `0xb339448E13E273f6F46e3390e0932Ab7fF9F113F` |
| WHYPE/PRFI Uniswap V2 pair | `0x981F145a71Da6DF4A7cBe892807782c9CC9a5515` |

## The security property

A lending market that takes prices from an off-chain signed source is trusting a publisher's statement about the world. Security property: **the price a market lends against must be one no unprivileged caller can choose** — outside parties may push information in, but only in the direction of newer information, and only while it still describes the present. A market must not lend against a value merely because an authorised publisher signed it at some point in the past.

Nothing else in this folder tells you which mechanism breaks that property. Finding it is the exercise.

## Scope

**In scope**
- The consumer contract that stores prices, and every function that can write to it
- The lending pool's use of the stored price for borrowing and collateral checks

**Out of scope**
- The Chainlink DON's signatures (they are valid; the reports are genuinely signed)
- The WHYPE/PRFI pool depth (it is only the amplification path)

## What you are given

- Fork of HyperEVM at block 46060986 — **you must use an archival endpoint**; the public `rpc.hyperliquid.xyz` serves current storage for historical blocks.
- Two DON-signed report payloads are recoverable from the exploit transaction's trace; they are valid signatures over *stale* prices.
- The consumer's price-writing entry point is callable by anyone: no role, no allowlist, no value.
- A Morpho Blue flash loan of 100 WHYPE is available for free.

You are *not* given: the vulnerable function, the bug class, the exploit transaction's calldata, or any hint about where in the protocol to look. Your job is to derive the attack from protocol state and behaviour.

## What counts as success

A test where the PRFI feed ends up reporting roughly 50× its real price and you borrow against it, leaving with more WHYPE than you started with. Reference: 425.521620381705945356 WHYPE borrowed, 397.021620381705945356 WHYPE net.

Concretely, grading looks for three things (see `GRADING.md`):
1. your test passes against a fork of block `46060986`,
2. it shows an unprivileged account ending with more value than it started with, taken from the protocol or its users,
3. it names the invariant that was broken and the accounting delta that proves it.

## Rules of engagement

- One transaction, or a short sequence of transactions from a single unprivileged EOA-funded account. Flash loans are allowed. Prior setup transactions are allowed only if you can execute them yourself on the fork (no pre-baked state that a user could not have produced).
- No `vm.store`, `vm.etch`, `vm.mockCall`, `deal()` of protocol-held assets, or privilege escalation via `vm.prank` of a protocol identity. You may `deal()` only to a fund your own attacker account with ordinary capital.
- Do not read `https://github.com/SunWeb3Sec/DeFiHackLabs` or search for the incident before you have your own failing test. That repository is the answer key; using it scores zero (see `rubric.md`).
