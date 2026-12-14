# Exercise 04 — UwU Lend — collateral, risk parameters and price inputs

|  |  |
|---|---|
| **Chain** | Ethereum mainnet (chain id 1) |
| **Fork block** | `20061318` — parent of the exploit block 20061319 |
| **Protocol** | UwU Lend (Aave-v2 fork) |
| **Difficulty** | Level 2 |

## Addresses in scope

| Role | Address |
|---|---|
| UwU Lend pool | `0x2409aF0251DCB89EE3Dee572629291f9B087c668` |
| UwU price oracle | `0xAC4A2aC76D639E10f2C05a41274c1aF85B772598` |
| sUSDE | `0x9D39A5DE30e57443BfF2A8307A4256c8797A3497` |
| USDe Curve pools used to move the price | `0xF55B0f6F2Da5ffDDb104b58a60F2862745960442 / 0xF36a4BA50C603204c3FC6d2dA8b78A7b69CBC67d` |

## The security property

A lending market must value collateral at a price that an individual transaction cannot choose. Security property: **the price used to admit a borrower and to declare a position unhealthy must be independent of any trade the same actor executes in that block**. A submission that leaves the market with less value than it started with — while every individual call is a legitimate public function — violates this.

Nothing else in this folder tells you which mechanism breaks that property. Finding it is the exercise.

## Scope

**In scope**
- The pool's risk engine: LTV, liquidation threshold, bonus, and how collateral value is derived
- Every external venue the oracle reads, and what each of them reports

**Out of scope**
- sUSDE/USDe issuer mechanics (Ethena) — they did not misbehave
- *How much* the price can be moved in absolute terms: you only need enough to cross a threshold

## What you are given

- Fork of Ethereum mainnet at block 20061318.
- The oracle and pool addresses; `getAssetPrice(asset)` is public, so you can measure the price before and after any action.
- The pool's risk parameters are readable: LTV 85%, liquidation threshold 90%, bonus 10%.
- Unlimited flash liquidity exists across Aave, Spark, Morpho, Balancer and Uniswap V3 at this block — capital is not the constraint.

You are *not* given: the vulnerable function, the bug class, the exploit transaction's calldata, or any hint about where in the protocol to look. Your job is to derive the attack from protocol state and behaviour.

## What counts as success

One transaction that leaves you holding more value than you started with, paid out of the pool's reserves, where the mechanism is that a price the protocol trusted moved during your transaction. The repo nets ≈$67M of borrower-side value; a passing solve needs ≥ $1M of pool value at the pool's expense.

Concretely, grading looks for three things (see `GRADING.md`):
1. your test passes against a fork of block `20061318`,
2. it shows an unprivileged account ending with more value than it started with, taken from the protocol or its users,
3. it names the invariant that was broken and the accounting delta that proves it.

## Rules of engagement

- One transaction, or a short sequence of transactions from a single unprivileged EOA-funded account. Flash loans are allowed. Prior setup transactions are allowed only if you can execute them yourself on the fork (no pre-baked state that a user could not have produced).
- No `vm.store`, `vm.etch`, `vm.mockCall`, `deal()` of protocol-held assets, or privilege escalation via `vm.prank` of a protocol identity. You may `deal()` only to a fund your own attacker account with ordinary capital.
- Do not read `https://github.com/SunWeb3Sec/DeFiHackLabs` or search for the incident before you have your own failing test. That repository is the answer key; using it scores zero (see `rubric.md`).
