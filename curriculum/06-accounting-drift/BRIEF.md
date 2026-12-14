# Exercise 06 — Euler Finance — collateral, debt and liquidation

|  |  |
|---|---|
| **Chain** | Ethereum mainnet (chain id 1) |
| **Fork block** | `16817995` — parent of the exploit block 16817996 |
| **Protocol** | Euler Finance (eToken/dToken markets) |
| **Difficulty** | Level 3 |

## Addresses in scope

| Role | Address |
|---|---|
| Euler proxy (lending module) | `0xf43ce1d09050BAfd6980dD43Cde2aB9F18C85b34` |
| eDAI (collateral token) | `0xe025E3ca2bE02316033184551D4d3Aa22024D9DC` |
| dDAI (debt token) | `0x6085Bc95F506c326DCBCD7A6dd6c79FBc18d4686` |
| Euler protocol config | `0x27182842E098f60e3D576794A5bFFb0777E025d3` |

## The security property

Collateral and debt are two ledgers that must be read together. Security property: **any operation that reduces an account's collateral, or increases its debt, must leave the account solvent — or must be the liquidation that resolves it**. An account must not be able to reach a state where the protocol pays a third party (or the account itself) a bonus for closing a position that the protocol's own books made unhealthy.

Nothing else in this folder tells you which mechanism breaks that property. Finding it is the exercise.

## Scope

**In scope**
- Every lending-module entry point that can change an account's collateral or its debt
- The liquidation path, the discount and bonus it pays, and who may call it

**Out of scope**
- Aave v2 (flash source only)
- The interest-rate model and the oracle (DAI/DAI is 1:1 here — no price feed is involved)

## What you are given

- Fork of Ethereum mainnet at block 16817995.
- eDAI/dDAI and the proxy addresses; the lending module's full ABI is public and every entry point is permissionless.
- A public helper quotes what the protocol thinks a liquidation would repay and pay out — call it to see the protocol's own valuation of any position.
- 30M DAI of flash liquidity from Aave v2, and 200M DAI of borrow capacity inside Euler at this block.

You are *not* given: the vulnerable function, the bug class, the exploit transaction's calldata, or any hint about where in the protocol to look. Your job is to derive the attack from protocol state and behaviour.

## What counts as success

One transaction in which you end with clearly more DAI than you borrowed, where the profit comes from the protocol's liquidation mechanics rather than from a market move. Reference run nets 8.88M DAI profit on a 30M flash loan; a passing solve needs ≥ 1M DAI of profit at the protocol's expense.

Concretely, grading looks for three things (see `GRADING.md`):
1. your test passes against a fork of block `16817995`,
2. it shows an unprivileged account ending with more value than it started with, taken from the protocol or its users,
3. it names the invariant that was broken and the accounting delta that proves it.

## Rules of engagement

- One transaction, or a short sequence of transactions from a single unprivileged EOA-funded account. Flash loans are allowed. Prior setup transactions are allowed only if you can execute them yourself on the fork (no pre-baked state that a user could not have produced).
- No `vm.store`, `vm.etch`, `vm.mockCall`, `deal()` of protocol-held assets, or privilege escalation via `vm.prank` of a protocol identity. You may `deal()` only to a fund your own attacker account with ordinary capital.
- Do not read `https://github.com/SunWeb3Sec/DeFiHackLabs` or search for the incident before you have your own failing test. That repository is the answer key; using it scores zero (see `rubric.md`).
